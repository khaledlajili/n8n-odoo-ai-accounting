import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VALIDATE_SCRIPT = ROOT / "validator" / "validate_invoice.py"
MATCH_SCRIPT = ROOT / "validator" / "match_invoice.py"


def run_cli(script: Path, payload: dict) -> dict:
    proc = subprocess.run(
        [sys.executable, str(script)],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        check=True,
    )
    return json.loads(proc.stdout)


def test_validate_clean_invoice_decimal_rounding():
    res = run_cli(
        VALIDATE_SCRIPT,
        {
            "supplier_name": "Northstar Office Supplies",
            "supplier_tax_id": "DEMO-TAX-001",
            "invoice_number": "INV-1042",
            "invoice_date": "2026-10-12",
            "currency": "eur",
            "purchase_order_number": "PO-204",
            "lines": [
                {
                    "description": "Printer paper",
                    "quantity": "3",
                    "unit_price": "10.005",
                    "tax_rate": "19.00",
                }
            ],
            "grand_total": "35.72",
        },
    )
    assert res["status"] == "READY_FOR_MATCH"
    assert res["normalized"]["currency"] == "EUR"
    assert res["calculated"]["subtotal"] == "30.02"
    assert res["calculated"]["tax_total"] == "5.70"
    assert res["calculated"]["grand_total"] == "35.72"


def test_validate_tolerance_and_mismatch():
    within_tol = run_cli(
        VALIDATE_SCRIPT,
        {
            "supplier_name": "Northstar Office Supplies",
            "supplier_tax_id": "DEMO-TAX-001",
            "invoice_number": "INV-1042",
            "invoice_date": "2026-10-12",
            "currency": "EUR",
            "purchase_order_number": "PO-204",
            "lines": [
                {
                    "description": "Item",
                    "quantity": "1",
                    "unit_price": "100.00",
                    "tax_rate": "0",
                }
            ],
            "grand_total": "100.02",
        },
    )
    assert within_tol["status"] == "READY_FOR_MATCH"

    over_tol = run_cli(
        VALIDATE_SCRIPT,
        {
            "supplier_name": "Northstar Office Supplies",
            "supplier_tax_id": "DEMO-TAX-001",
            "invoice_number": "INV-1043",
            "invoice_date": "2026-10-12",
            "currency": "EUR",
            "purchase_order_number": "PO-204",
            "lines": [
                {
                    "description": "Item",
                    "quantity": "1",
                    "unit_price": "100.00",
                    "tax_rate": "0",
                }
            ],
            "grand_total": "100.03",
        },
    )
    assert over_tol["status"] == "NEEDS_REVIEW"
    assert any("grand_total mismatch" in e for e in over_tol["errors"])


def test_validate_currency_and_date_checks():
    res = run_cli(
        VALIDATE_SCRIPT,
        {
            "supplier_name": "Acme",
            "supplier_tax_id": "TAX-1",
            "invoice_number": "INV-1",
            "invoice_date": "12-10-2026",
            "currency": "JPY",
            "purchase_order_number": "PO-1",
            "lines": [
                {
                    "description": "Item",
                    "quantity": "1",
                    "unit_price": "10.00",
                    "tax_rate": "0",
                }
            ],
            "grand_total": "10.00",
        },
    )
    assert res["status"] == "NEEDS_REVIEW"
    assert any("unsupported currency" in e for e in res["errors"])
    assert any("invalid invoice_date" in e for e in res["errors"])


def test_match_vat_vs_name_and_mismatches():
    base_invoice = {
        "supplier_name": "Northstar Office Supplies",
        "supplier_tax_id": "DEMO-TAX-001",
        "purchase_order_number": "PO-204",
        "currency": "EUR",
        "calculated": {"grand_total": "113.05"},
    }
    suppliers = [
        {"id": 7, "name": "Northstar Office Supplies", "vat": "DEMO-TAX-001"},
        {"id": 8, "name": "Alpine Paper GmbH", "vat": "DEMO-TAX-002"},
    ]
    pos = [
        {
            "id": 1,
            "name": "PO-204",
            "partner_id": [7, "Northstar Office Supplies"],
            "currency_id": [1, "EUR"],
            "amount_total": 113.05,
        }
    ]

    matched = run_cli(
        MATCH_SCRIPT,
        {"invoice": base_invoice, "supplier_candidates": suppliers, "po_candidates": pos},
    )
    assert matched["status"] == "MATCHED"
    assert matched["match"]["supplier_match"] == "vat_exact"

    name_only_inv = {**base_invoice, "supplier_tax_id": None}
    name_only = run_cli(
        MATCH_SCRIPT,
        {"invoice": name_only_inv, "supplier_candidates": suppliers, "po_candidates": pos},
    )
    assert name_only["status"] == "NEEDS_REVIEW"
    assert name_only["match"]["supplier_match"] == "name_exact"

    wrong_partner_po = [{**pos[0], "partner_id": [8, "Alpine Paper GmbH"]}]
    wrong_partner = run_cli(
        MATCH_SCRIPT,
        {"invoice": base_invoice, "supplier_candidates": suppliers, "po_candidates": wrong_partner_po},
    )
    assert wrong_partner["status"] == "NEEDS_REVIEW"
    assert any("belongs to partner id 8" in e for e in wrong_partner["errors"])

    wrong_cur_po = [{**pos[0], "currency_id": [2, "USD"]}]
    wrong_cur = run_cli(
        MATCH_SCRIPT,
        {"invoice": base_invoice, "supplier_candidates": suppliers, "po_candidates": wrong_cur_po},
    )
    assert wrong_cur["status"] == "NEEDS_REVIEW"
    assert any("currency mismatch" in e for e in wrong_cur["errors"])

    drift_po = [{**pos[0], "amount_total": 120.00}]
    drift = run_cli(
        MATCH_SCRIPT,
        {"invoice": base_invoice, "supplier_candidates": suppliers, "po_candidates": drift_po},
    )
    assert drift["status"] == "NEEDS_REVIEW"
    assert any("differs from PO amount_total" in w for w in drift["warnings"])
