import base64
import json
import os
import urllib.error
import urllib.request
import uuid

from odoo import api, fields, models
from odoo.exceptions import UserError

DEFAULT_N8N_WEBHOOK_BASE = "http://n8n:5678/webhook"


def _webhook_base(env):
    param_val = env["ir.config_parameter"].sudo().get_param("northstar_demo.n8n_webhook_base")
    base = (param_val or os.environ.get("N8N_WEBHOOK_BASE") or DEFAULT_N8N_WEBHOOK_BASE).strip()
    if base.endswith("/webhook"):
        return base.rstrip("/")
    return f"{base.rstrip('/')}/webhook"


def _call_webhook(env, path, payload=None, files=None):
    url = f"{_webhook_base(env)}/{path.lstrip('/')}"
    try:
        if files:
            boundary = f"----NorthstarBoundary{uuid.uuid4().hex}"
            body = bytearray()
            for key, (fname, data, ctype) in files.items():
                body.extend(f"--{boundary}\r\n".encode())
                body.extend(
                    f'Content-Disposition: form-data; name="{key}"; filename="{fname}"\r\n'.encode()
                )
                body.extend(f"Content-Type: {ctype}\r\n\r\n".encode())
                body.extend(data)
                body.extend(b"\r\n")
            for k, v in (payload or {}).items():
                if v is None:
                    continue
                body.extend(f"--{boundary}\r\n".encode())
                body.extend(f'Content-Disposition: form-data; name="{k}"\r\n\r\n'.encode())
                body.extend(str(v).encode())
                body.extend(b"\r\n")
            body.extend(f"--{boundary}--\r\n".encode())
            req = urllib.request.Request(
                url,
                data=bytes(body),
                headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
                method="POST",
            )
        else:
            req = urllib.request.Request(
                url,
                data=json.dumps(payload or {}).encode(),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
        with urllib.request.urlopen(req, timeout=120) as resp:
            raw_text = resp.read().decode("utf-8", errors="replace")
            try:
                return json.loads(raw_text)
            except ValueError:
                return {"output": raw_text}
    except urllib.error.HTTPError as err:
        detail = err.read().decode("utf-8", errors="replace") if err.fp else ""
        raise UserError(f"Webhook error {err.code} on {path}: {detail[:800]}")
    except Exception as err:
        raise UserError(f"Could not reach n8n webhook '{path}': {err}")


def _extract(result):
    root = result if isinstance(result, dict) else {"output": str(result)}
    data = root.get("data") if isinstance(root.get("data"), dict) else root
    inv = data.get("invoice") if isinstance(data.get("invoice"), dict) else {}
    match_block = data.get("match_result") if isinstance(data.get("match_result"), dict) else data
    match_info = match_block.get("match") if isinstance(match_block.get("match"), dict) else {}
    total_raw = inv.get("grand_total")
    if total_raw is None and isinstance(data.get("calculated"), dict):
        total_raw = data["calculated"].get("grand_total")
    notes = []
    for key in ("errors", "warnings"):
        for container in (root, data, match_block):
            if isinstance(container, dict) and isinstance(container.get(key), list):
                label = "ERROR" if key == "errors" else "WARNING"
                for item in container[key]:
                    entry = f"[{label}] {item}"
                    if entry not in notes:
                        notes.append(entry)
    status = data.get("status") or root.get("status") or match_block.get("status") or ""
    bill_raw = data.get("odoo_bill_name") or root.get("odoo_bill_name") or ""
    return {
        "request_id": data.get("request_id") or root.get("request_id") or False,
        "review_id": data.get("review_id") or root.get("review_id") or False,
        "status": status or False,
        "match_status": match_block.get("status") or False,
        "supplier_name": inv.get("supplier_name") or match_info.get("supplier_name") or False,
        "po_name": inv.get("purchase_order_number") or match_info.get("po_name") or False,
        "invoice_number": inv.get("invoice_number") or False,
        "grand_total": str(total_raw) if total_raw not in (None, False, "") else False,
        "bill_name": str(bill_raw) if bill_raw not in (None, False, "") else False,
        "message": data.get("message") or root.get("message") or "Completed.",
        "notes": "\n".join(notes) or False,
    }


class NorthstarDemoWizard(models.TransientModel):
    _name = "northstar.demo.wizard"
    _description = "Process Invoice"

    pdf_file = fields.Binary(string="Invoice PDF")
    pdf_filename = fields.Char()
    name = fields.Char(default="Process Invoice", required=True)
    request_id = fields.Char(readonly=True)
    review_id = fields.Char(readonly=True)
    status = fields.Selection(
        [
            ("pending", "Pending"),
            ("approved", "Approved"),
            ("rejected", "Rejected"),
        ],
        readonly=True,
    )
    match_status = fields.Char(readonly=True)
    supplier_name = fields.Char(readonly=True)
    po_name = fields.Char(readonly=True)
    invoice_number = fields.Char(readonly=True)
    grand_total = fields.Char(readonly=True)
    bill_name = fields.Char(readonly=True)
    message = fields.Text(readonly=True)
    notes = fields.Text(readonly=True)
    result_json = fields.Text(readonly=True)

    def _compute_display_name(self):
        for rec in self:
            rec.display_name = "Process Invoice"

    @api.model
    def action_open(self):
        record = self.create({})
        return {
            "type": "ir.actions.act_window",
            "name": "Process Invoice",
            "res_model": self._name,
            "res_id": record.id,
            "view_mode": "form",
            "target": "current",
        }

    def action_process(self):
        self.ensure_one()
        if (self.status or "").lower() in ("approved", "rejected"):
            raise UserError(f"This invoice is already {self.status}. Upload it again from a new Process Invoice.")
        if not self.pdf_file:
            raise UserError("Upload a PDF invoice first.")
        filename = self.pdf_filename or "invoice.pdf"
        req_id = f"REQ-{uuid.uuid4().hex[:8]}"
        result = _call_webhook(
            self.env,
            "invoice-intake",
            payload={"request_id": req_id},
            files={"invoice_pdf": (filename, base64.b64decode(self.pdf_file), "application/pdf")},
        )
        vals = _extract(result)
        vals["request_id"] = req_id
        raw_status = str(vals.get("status") or "").lower()
        vals["status"] = raw_status if raw_status in ("pending", "approved", "rejected") else False
        vals["result_json"] = json.dumps(result, indent=2, default=str)
        self.write(vals)
        return False

    def action_approve(self):
        return self._decide("approve")

    def action_reject(self):
        return self._decide("reject")

    def _decide(self, decision):
        self.ensure_one()
        current = (self.status or "").lower()
        if current in ("approved", "rejected"):
            raise UserError(f"This invoice is already {current}. Approve and Reject can only be used once.")
        if current != "pending" or not self.review_id:
            raise UserError("Approve and Reject are available only after Process returns status Pending.")
        result = _call_webhook(
            self.env,
            "wf03",
            payload={
                "action": "decide",
                "review_id": self.review_id,
                "decision": decision,
                "reviewer": self.env.user.login,
                "reason": f"{decision} by {self.env.user.name}",
            },
        )
        vals = _extract(result)
        self.write({
            "status": "approved" if decision == "approve" else "rejected",
            "bill_name": vals["bill_name"] or self.bill_name,
            "message": vals["message"] or f"Decision '{decision}' recorded.",
            "result_json": json.dumps(result, indent=2, default=str),
        })
        return False


class NorthstarAgentWizard(models.TransientModel):
    _name = "northstar.agent.wizard"
    _description = "Accounting Assistant"

    message = fields.Text(string="Question")
    reply = fields.Text(readonly=True)
    history = fields.Text(readonly=True)
    name = fields.Char(default="Accounting Assistant", required=True)

    def _compute_display_name(self):
        for rec in self:
            rec.display_name = "Accounting Assistant"

    @api.model
    def action_open(self):
        record = self.create({})
        return {
            "type": "ir.actions.act_window",
            "name": "Accounting Assistant",
            "res_model": self._name,
            "res_id": record.id,
            "view_mode": "form",
            "target": "current",
        }

    def action_ask(self):
        self.ensure_one()
        question = (self.message or "").strip()
        if not question:
            raise UserError("Type a question first, then click Ask.")
        result = _call_webhook(self.env, "wf04-agent", payload={"message": question})
        if isinstance(result, dict):
            nested = result.get("data") if isinstance(result.get("data"), dict) else {}
            reply = (
                result.get("output")
                or result.get("text")
                or nested.get("output")
                or nested.get("text")
                or result.get("message")
                or json.dumps(result, indent=2, default=str)
            )
        else:
            reply = str(result)
        previous = (self.history or "").strip()
        turn = f"You: {question}\nAssistant: {reply}"
        self.write({
            "reply": reply,
            "history": f"{previous}\n\n{turn}".strip() if previous else turn,
            "message": "",
        })
        return False

