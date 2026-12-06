# Northstar AI Invoice

Odoo 17, n8n, and a small FastAPI validator. Upload a supplier invoice PDF, match it to a purchase order, and approve a draft vendor bill. An accounting assistant answers questions against the same Odoo data.

## Setup

Requires Docker and Python 3. Put a Groq API key in `.env` after the first step creates that file, or before you run step 07.

```bash
./scripts/01-env.sh
./scripts/setup.sh
```

That runs these scripts in order. You can also run any one of them again on its own.

| Script | What it does |
|---|---|
| `scripts/01-env.sh` | Create `.env`, the virtualenv, and the sample PDFs |
| `scripts/02-up.sh` | Build and start Postgres, Odoo, n8n, and the validator |
| `scripts/03-provision-odoo.sh` | Set the admin login and save the Odoo API key |
| `scripts/04-module.sh` | Install or upgrade the AI Invoice module |
| `scripts/05-chart.sh` | Create the purchase journal used when approving a bill |
| `scripts/06-seed.sh` | Load the demo supplier, product, and purchase order |
| `scripts/07-n8n.sh` | Create the n8n owner and publish the workflows |
| `scripts/08-verify.sh` | Check that the validator can log in to Odoo |

## Use it

- Odoo: http://localhost:8069 — login is `ODOO_ADMIN_EMAIL` / `ODOO_ADMIN_PASSWORD` in `.env`
- n8n: http://localhost:5678 — login is `N8N_OWNER_EMAIL` / `N8N_OWNER_PASSWORD` in `.env`
- In Odoo, open **AI Invoice**. Process `sample-data/invoices/INV-1042_clean.pdf`, then Approve. The mismatch and missing-field PDFs stop before a bill is created.

```bash
./scripts/test.sh        # unit tests and the three sample invoices
./scripts/test.sh e2e    # also approve the clean invoice through the webhook
./scripts/clean.sh       # stop the stack and delete its data
./scripts/backup.sh backup
```

## Layout

| Path | What it is |
|---|---|
| `odoo-addons/northstar_demo` | Odoo module: Process Invoice and Accounting Assistant |
| `validator` | FastAPI service used by the n8n workflows |
| `workflows` | n8n workflow exports |
| `helpers` | Host scripts: sample PDFs, Odoo seed, login check |
| `docker` | Postgres init and the Odoo entrypoint |
| `scripts` | Ordered local setup |
