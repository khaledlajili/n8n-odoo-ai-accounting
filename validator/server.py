from contextlib import asynccontextmanager
import json
import subprocess
import sys
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

import odoo_proxy
import reviews


@asynccontextmanager
async def lifespan(_app: FastAPI):
    reviews.ensure_schema()
    yield


app = FastAPI(title="Northstar Validator & Odoo Proxy", lifespan=lifespan)


def _error_response(exc: Exception, status_code: int = 500) -> JSONResponse:
    if isinstance(exc, (KeyError, ValueError, json.JSONDecodeError)):
        status_code = 400
    elif isinstance(exc, LookupError):
        status_code = 404
    return JSONResponse({"error": str(exc)}, status_code=status_code)


def _run_script(path, payload):
    proc = subprocess.run(
        [sys.executable, path],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        return JSONResponse(
            {"status": "ERROR", "stderr": proc.stderr},
            status_code=500,
        )
    return JSONResponse(json.loads(proc.stdout))


@app.get("/healthz")
async def healthz():
    return {"status": "ok"}


@app.post("/validate")
async def validate(req: Request):
    try:
        return _run_script("/app/validate_invoice.py", await req.json())
    except Exception as e:
        return _error_response(e)


@app.post("/match")
async def match(req: Request):
    try:
        return _run_script("/app/match_invoice.py", await req.json())
    except Exception as e:
        return _error_response(e)


# ---------- Odoo proxy ----------
@app.post("/odoo/search_read")
async def odoo_search_read(req: Request):
    try:
        return JSONResponse(odoo_proxy.search_read(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/odoo/search")
async def odoo_search(req: Request):
    try:
        return JSONResponse(odoo_proxy.search(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/odoo/create")
async def odoo_create(req: Request):
    try:
        return JSONResponse(odoo_proxy.create(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/odoo/read")
async def odoo_read(req: Request):
    try:
        return JSONResponse(odoo_proxy.read(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/odoo/po_with_lines")
async def odoo_po_with_lines(req: Request):
    try:
        return JSONResponse(odoo_proxy.po_with_lines(await req.json()))
    except Exception as e:
        return _error_response(e)


# ---------- review state ----------
@app.post("/review/prepare")
async def review_prepare(req: Request):
    try:
        return JSONResponse(reviews.prepare(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/review/decide")
async def review_decide(req: Request):
    try:
        return JSONResponse(reviews.decide(await req.json()))
    except Exception as e:
        return _error_response(e)


@app.post("/review/get")
async def review_get(req: Request):
    try:
        p = await req.json()
        r = (
            reviews.get(p.get("review_id"))
            if p.get("review_id")
            else reviews.find_by_request(p.get("request_id"))
        )
        if not r:
            return JSONResponse({"error": "not found"}, status_code=404)
        return JSONResponse(r)
    except Exception as e:
        return _error_response(e)


@app.post("/review/find")
async def review_find(req: Request):
    try:
        p = await req.json()
        r = None
        if p.get("review_id"):
            r = reviews.get(p["review_id"])
        elif p.get("request_id"):
            r = reviews.find_by_request(p["request_id"])
        elif p.get("invoice_number"):
            r = reviews.find_by_invoice_number(p["invoice_number"])
        if not r:
            return JSONResponse({"error": "not found"}, status_code=404)
        return JSONResponse(r)
    except Exception as e:
        return _error_response(e)


@app.post("/review/prepare_from_request")
async def review_prepare_from_request(req: Request):
    try:
        p = await req.json() if req.headers.get("content-length") not in (None, "0") else {}
        rid = (p or {}).get("request_id") if isinstance(p, dict) else None
        if not rid:
            return JSONResponse(
                {
                    "error": "request_id is required",
                    "hint": "Ask the user for the request_id, or look it up by invoice number.",
                },
                status_code=400,
            )
        res = reviews.prepare_from_request(rid)
        return JSONResponse(res, status_code=404 if "error" in res else 200)
    except Exception as e:
        return _error_response(e)


# ---------- flat tool endpoints for AI Agent (toolWorkflow) ----------
def _q(p, k):
    v = (p or {}).get(k)
    return v.strip() if isinstance(v, str) else ""


@app.post("/tool/lookup_supplier")
async def tool_lookup_supplier(req: Request):
    try:
        p = await req.json()
        q = _q(p, "query")
        if not q:
            return JSONResponse({"result": [], "note": "empty query"})
        return JSONResponse(
            odoo_proxy.search_read(
                {
                    "model": "res.partner",
                    "domain": [
                        ["supplier_rank", ">", 0],
                        "|",
                        ["vat", "=", q],
                        ["name", "ilike", q],
                    ],
                    "fields": ["id", "name", "vat"],
                    "limit": 5,
                }
            )
        )
    except Exception as e:
        return _error_response(e)


@app.post("/tool/lookup_purchase_order")
async def tool_lookup_purchase_order(req: Request):
    try:
        p = await req.json()
        name = _q(p, "po_name") or _q(p, "query")
        if not name:
            return JSONResponse({"error": "po_name is required"}, status_code=400)
        return JSONResponse(odoo_proxy.po_with_lines({"name": name}))
    except Exception as e:
        return _error_response(e)


@app.post("/tool/invoice_status")
async def tool_invoice_status(req: Request):
    try:
        p = await req.json()
        q = _q(p, "query")
        if not q:
            return JSONResponse({"error": "query is required"}, status_code=400)
        r = reviews.find_by_request(q) or reviews.find_by_invoice_number(q)
        if r:
            return JSONResponse(r)
        return JSONResponse(
            {
                "error": "not found",
                "query": q,
                "hint": "Invoice not processed, or identifier is wrong.",
            },
            status_code=404,
        )
    except Exception as e:
        return _error_response(e)


@app.post("/tool/bill_status")
async def tool_bill_status(req: Request):
    try:
        p = await req.json()
        q = _q(p, "lookup")
        if not q:
            return JSONResponse({"error": "lookup is required"}, status_code=400)
        return JSONResponse(
            odoo_proxy.search_read(
                {
                    "model": "account.move",
                    "domain": [
                        ["move_type", "=", "in_invoice"],
                        "|",
                        ["name", "=", q],
                        ["ref", "=", q],
                    ],
                    "fields": ["id", "name", "state", "amount_total", "currency_id", "ref"],
                    "limit": 5,
                }
            )
        )
    except Exception as e:
        return _error_response(e)


async def _tool_review_lookup(req: Request, hint: str):
    try:
        p = await req.json()
        rid = _q(p, "request_id")
        if not rid:
            return JSONResponse({"error": "request_id is required", "hint": hint}, status_code=400)
        res = reviews.prepare_from_request(rid)
        return JSONResponse(res, status_code=404 if "error" in res else 200)
    except Exception as e:
        return _error_response(e)


@app.post("/tool/prepare_draft")
async def tool_prepare_draft(req: Request):
    return await _tool_review_lookup(
        req, "Ask the user for the request_id, or use invoice_status first."
    )


@app.post("/tool/escalate")
async def tool_escalate(req: Request):
    return await _tool_review_lookup(req, "Provide a valid request_id to escalate.")
