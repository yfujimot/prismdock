#!/usr/bin/env python3
"""
Automates Polar.sh setup for PrismDock (YF Apps):
  1. Creates (or reuses) 2 License Key benefits (1 Mac slot for Solo, 3 Mac slots for Pro)
  2. Creates (or reuses) 2 one-time Products ($14.99 Solo Mac, $24.99 Pro Multi-Mac) with those benefits attached
  3. Creates 2 hosted Checkout Links (https://buy.polar.sh/...)
  4. Patches Sources/Services/LicenseManager.swift & landing/index.html automatically

Usage:
  POLAR_TOKEN_FILE=/path/to/token python3 scripts/configure-polar.sh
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


def polar_req(method: str, path: str, payload=None, allow_error=False):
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
            return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        if allow_error:
            try:
                return e.code, json.loads(body)
            except Exception:
                return e.code, {"raw": body}
        print(f"Polar API error {e.code} on {method} {path}: {body}", file=sys.stderr)
        sys.exit(1)


# 1. Try optional org lookup (succeeds if organizations:read is enabled; otherwise OAT infers org automatically)
org_id = None
status, org_resp = polar_req("GET", "/organizations/?limit=5", allow_error=True)
if status == 200 and org_resp.get("items"):
    org_id = org_resp["items"][0]["id"]
    print(f"==> Discovered organization via /organizations: {org_id}")

# Check existing benefits so we don't duplicate
existing_benefits = {}
b_status, b_resp = polar_req("GET", "/benefits/?limit=50", allow_error=True)
if b_status == 200:
    for item in b_resp.get("items", []):
        existing_benefits[item.get("description", "")] = item
        if not org_id and item.get("organization_id"):
            org_id = item["organization_id"]

def ensure_license_benefit(description: str, prefix: str, limit: int):
    global org_id
    if description in existing_benefits:
        b = existing_benefits[description]
        print(f"==> Reusing existing benefit '{description}': {b['id']}")
        return b
    body = {
        "type": "license_keys",
        "description": description,
        "properties": {
            "prefix": prefix,
            "activations": {
                "limit": limit,
                "enable_customer_admin": True
            }
        }
    }
    _, created = polar_req("POST", "/benefits/", body)
    if not org_id and created.get("organization_id"):
        org_id = created["organization_id"]
    print(f"==> Created License Key benefit '{description}': {created['id']}")
    return created

solo_benefit = ensure_license_benefit("PrismDock Solo Mac License (1 Mac)", "PRISM-SOLO", 1)
pro_benefit = ensure_license_benefit("PrismDock Pro Multi-Mac License (3 Macs)", "PRISM-PRO", 3)

# 2. Check existing products so we don't duplicate
existing_products = {}
p_status, p_resp = polar_req("GET", "/products/?limit=50", allow_error=True)
if p_status == 200:
    for item in p_resp.get("items", []):
        existing_products[item.get("name", "")] = item
        if not org_id and item.get("organization_id"):
            org_id = item["organization_id"]

def ensure_product(name: str, description: str, price_cents: int, benefit_id: str):
    global org_id
    if name in existing_products:
        prod = existing_products[name]
        print(f"==> Reusing existing product '{name}': {prod['id']}")
    else:
        body = {
            "name": name,
            "description": description,
            "recurring_interval": None,
            "prices": [{
                "amount_type": "fixed",
                "price_amount": price_cents,
                "price_currency": "usd"
            }]
        }
        _, prod = polar_req("POST", "/products/", body)
        if not org_id and prod.get("organization_id"):
            org_id = prod["organization_id"]
        print(f"==> Created product '{name}': {prod['id']}")

    polar_req("POST", f"/products/{prod['id']}/benefits", {"benefits": [benefit_id]})
    return prod

solo_prod = ensure_product(
    "PrismDock — Solo Mac",
    "One-time purchase for 1 Mac. All PrismDock v1.x updates included. Transfer between Macs anytime.",
    1499,
    solo_benefit["id"]
)
pro_prod = ensure_product(
    "PrismDock — Pro Multi-Mac",
    "One-time purchase for up to 3 Macs. All future updates + priority YF Apps support.",
    2499,
    pro_benefit["id"]
)

if not org_id:
    print("ERROR: Could not determine Polar organization_id from API responses.", file=sys.stderr)
    sys.exit(1)

print(f"==> Polar Organization ID: {org_id}")

# 3. Create Hosted Checkout Links
_, solo_link = polar_req("POST", "/checkout-links/", {
    "payment_processor": "stripe",
    "products": [solo_prod["id"]],
    "label": "PrismDock Solo Mac ($14.99)",
    "success_url": "https://prismdock-yf.netlify.app/#pricing"
})
_, pro_link = polar_req("POST", "/checkout-links/", {
    "payment_processor": "stripe",
    "products": [pro_prod["id"]],
    "label": "PrismDock Pro Multi-Mac ($24.99)",
    "success_url": "https://prismdock-yf.netlify.app/#pricing"
})

solo_url = solo_link["url"]
pro_url = pro_link["url"]
print(f"==> Solo Checkout URL: {solo_url}")
print(f"==> Pro Checkout URL:  {pro_url}")

# 4. Patch LicenseManager.swift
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

# 5. Patch landing/index.html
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
