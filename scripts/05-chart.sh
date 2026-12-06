#!/usr/bin/env bash
# Create a purchase journal and payable account when the image has no chart template.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

echo "[05] Ensuring a purchase journal exists..."
odoo_shell <<'PY'
company = env.company.sudo()
Account = env["account.account"].sudo()
Journal = env["account.journal"].sudo()

def account(code, name, account_type, reconcile=False):
    found = Account.search([("code", "=", code), ("company_id", "=", company.id)], limit=1)
    if found:
        return found
    return Account.create({
        "code": code,
        "name": name,
        "account_type": account_type,
        "reconcile": reconcile,
        "company_id": company.id,
    })

expense = Account.search([
    ("account_type", "=", "expense"),
    ("company_id", "=", company.id),
], limit=1) or account("600000", "Expenses", "expense")

payable = Account.search([
    ("account_type", "=", "liability_payable"),
    ("company_id", "=", company.id),
], limit=1) or account("211000", "Account Payable", "liability_payable", reconcile=True)

journal = Journal.search([("type", "=", "purchase"), ("company_id", "=", company.id)], limit=1)
if not journal:
    journal = Journal.create({
        "name": "Vendor Bills",
        "code": "BILL",
        "type": "purchase",
        "company_id": company.id,
        "default_account_id": expense.id,
    })
    print(f"JOURNAL_CREATED:{journal.id}:{journal.code}")
elif not journal.default_account_id:
    journal.default_account_id = expense.id
    print(f"JOURNAL_OK:{journal.id}:{journal.code}")
else:
    print(f"JOURNAL_OK:{journal.id}:{journal.code}")

field = env["ir.model.fields"]._get("res.partner", "property_account_payable_id")
prop = env["ir.property"].sudo().search([
    ("fields_id", "=", field.id),
    ("company_id", "=", company.id),
    ("res_id", "=", False),
], limit=1)
vals = {
    "name": "property_account_payable_id",
    "fields_id": field.id,
    "company_id": company.id,
    "type": "many2one",
    "value_reference": f"account.account,{payable.id}",
}
if prop:
    prop.write(vals)
else:
    env["ir.property"].sudo().create(vals)
print(f"PAYABLE_OK:{payable.code}")

tax = env["account.tax"].sudo().search([
    ("type_tax_use", "=", "purchase"),
    ("amount", "=", 19),
    ("company_id", "=", company.id),
], limit=1)
if not tax:
    try:
        tax = env["account.tax"].sudo().create({
            "name": "19% Purchase",
            "amount": 19.0,
            "amount_type": "percent",
            "type_tax_use": "purchase",
            "company_id": company.id,
        })
        print(f"TAX_CREATED:{tax.id}")
    except Exception as err:
        print(f"TAX_SKIP:{err}")
else:
    print(f"TAX_OK:{tax.id}")

eur = env["res.currency"].with_context(active_test=False).sudo().search([("name", "=", "EUR")], limit=1)
if eur and not eur.active:
    eur.active = True
    print(f"EUR_ACTIVATED:{eur.id}")

env.cr.commit()
print("CHART_READY")
PY

echo "[05] Restarting Odoo..."
docker compose restart odoo
wait_http "http://localhost:8069/web/login" "Odoo"
echo "[05] Purchase journal is ready."
echo "[05] Next: ./scripts/06-seed.sh"
