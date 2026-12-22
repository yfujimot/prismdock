#!/usr/bin/env python3
"""
Automates Polar.sh setup for PrismDock (YF Apps):
  1. Discovers your Polar organization_id
  2. Creates 2 License Key benefits (1 Mac slot for Solo, 3 Mac slots for Pro)
  3. Creates 2 one-time Products ($14.99 Solo Mac, $24.99 Pro Multi-Mac) with those benefits attached
  4. Creates 2 hosted Checkout Links (https://buy.polar.sh/...)
  5. Patches Sources/Services/LicenseManager.swift & landing/index.html automatically

Usage:
  POLAR_ACCESS_TOKEN=<your_org_access_token> python3 scripts/configure-polar.sh
"""
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request

TOKEN = os.environ.get("POLAR_ACCESS_TOKEN", "").strip()
if not TOKEN:
    token_file = os.environ.get("POLAR_TOKEN_FILE", "").strip()
    if token_file and os.path.exists(token_file):
        TOKEN = pathlib.Path(token_file).read_text().strip()

if not TOKEN:
    print("ERROR: Set POLAR_ACCESS_TOKEN (or POLAR_TOKEN_FILE) before running.", file=sys.stderr)
    sys.exit(1)

API = os.environ.get("POLAR_API_BASE", "https://api.polar.sh/v1").rstrip("/")
ROOT = pathlib.Path(__file__).resolve().parent.parent


def polar_req(method: str, path: str, payload=None):
    url = f"{API}{path}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {TOKEN}",
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "PrismDock-Setup/1.0",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        print(f"Polar API error {e.code} on {method} {path}: {body}", file=sys.stderr)
        sys.exit(1)


# 1. Discover Organization
orgs = polar_req("GET", "/organizations?limit=10").get("items", [])
if not orgs:
    print("ERROR: No Polar organization found for this token. Create an org at https://polar.sh first.", file=sys.stderr)
    sys.exit(1)
org = orgs[0]
org_id = org["id"]
org_name = org.get("name", org.get("slug", org_id))
print(f"==> Using Polar organization: {org_name} ({org_id})")

# 2. Create License Key Benefits
solo_benefit = polar_req("POST", "/benefits", {
    "type": "license_keys",
    "organization_id": org_id,
    "description": "PrismDock Solo Mac License (1 Mac)",
    "properties": {
        "prefix": "PRISM-SOLO",
        "activations": {
            "limit": 1,
            "enable_customer_admin": True
        }
    }
})
pro_benefit = polar_req("POST", "/benefits", {
    "type": "license_keys",
    "organization_id": org_id,
    "description": "PrismDock Pro Multi-Mac License (3 Macs)",
    "properties": {
        "prefix": "PRISM-PRO",
        "activations": {
            "limit": 3,
            "enable_customer_admin": True
        }
    }
})
print(f"==> Created License Key benefits: solo={solo_benefit['id']}, pro={pro_benefit['id']}")

# 3. Create One-Time Products ($14.99 & $24.99)
solo_prod = polar_req("POST", "/products", {
    "name": "PrismDock — Solo Mac",
    "description": "One-time purchase for 1 Mac. All PrismDock v1.x updates included. Transfer between Macs anytime.",
    "organization_id": org_id,
    "recurring_interval": None,
    "prices": [{
        "amount_type": "fixed",
        "price_amount": 1499,
        "price_currency": "usd"
    }]
})
pro_prod = polar_req("POST", "/products", {
    "name": "PrismDock — Pro Multi-Mac",
    "description": "One-time purchase for up to 3 Macs. All future updates + priority YF Apps support.",
    "organization_id": org_id,
    "recurring_interval": None,
    "prices": [{
        "amount_type": "fixed",
        "price_amount": 2499,
        "price_currency": "usd"
    }]
})

# Attach license key benefits to each product
polar_req("POST", f"/products/{solo_prod['id']}/benefits", {"benefits": [solo_benefit["id"]]})
polar_req("POST", f"/products/{pro_prod['id']}/benefits", {"benefits": [pro_benefit["id"]]})
print(f"==> Created products & attached license benefits: solo={solo_prod['id']}, pro={pro_prod['id']}")

# 4. Create Hosted Checkout Links
solo_link = polar_req("POST", "/checkout-links", {
    "payment_processor": "stripe",
    "products": [solo_prod["id"]],
    "label": "PrismDock Solo Mac ($14.99)",
    "success_url": "https://prismdock-yf.netlify.app/#pricing"
})
pro_link = polar_req("POST", "/checkout-links", {
    "payment_processor": "stripe",
    "products": [pro_prod["id"]],
    "label": "PrismDock Pro Multi-Mac ($24.99)",
    "success_url": "https://prismdock-yf.netlify.app/#pricing"
})

solo_url = solo_link["url"]
pro_url = pro_link["url"]
print(f"==> Solo Checkout URL: {solo_url}")
print(f"==> Pro Checkout URL:  {pro_url}")

# 5. Patch LicenseManager.swift
lm_path = ROOT / "Sources/Services/LicenseManager.swift"
lm_text = lm_path.read_text()
lm_text = re.sub(
    r'static let polarOrganizationID: String = "[^"]*"',
    f'static let polarOrganizationID: String = "{org_id}"',
    lm_text
)
lm_text = re.sub(
    r'static let soloCheckoutURL = URL\(string: "[^"]*"\)!',
    f'static let soloCheckoutURL = URL(string: "{solo_url}")!',
    lm_text
)
lm_text = re.sub(
    r'static let proCheckoutURL = URL\(string: "[^"]*"\)!',
    f'static let proCheckoutURL = URL(string: "{pro_url}")!',
    lm_text
)
lm_path.write_text(lm_text)

# 6. Patch landing/index.html
html_path = ROOT / "landing/index.html"
html_text = html_path.read_text()
html_text = re.sub(
    r'"Solo Mac \(\$14\.99 one-time\)": "[^"]*"',
    f'"Solo Mac ($14.99 one-time)": "{solo_url}"',
    html_text
)
html_text = re.sub(
    r'"Pro Multi-Mac \(\$24\.99 one-time\)": "[^"]*"',
    f'"Pro Multi-Mac ($24.99 one-time)": "{pro_url}"',
    html_text
)
html_path.write_text(html_text)

print("==> SUCCESS: Patched LicenseManager.swift and landing/index.html with live Polar.sh IDs & Checkout Links!")
