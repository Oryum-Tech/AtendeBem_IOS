<claude-mem-context>
# Recent Activity

### Oct 12, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #24076 | 8:07 PM | ○ | set_alias shares one namespace with canonical names, refuses conflicts, and bumps the customer revision on every alias | ~569 |
| #23912 | 7:50 PM | ○ | How daily entries are created: HMAC-signed quote token, then a sale or a quote conversion | ~522 |
| #23732 | 7:40 PM | ○ | gas_erp.mutate enforces idempotency keys and revisions; gas_discounts.quote validates coupons | ~506 |
| #23711 | " | ○ | ERP records and intents share company-scoped unique constraints, and the app uses an explicit CSRF exemption list | ~688 |
| #23685 | 7:38 PM | ○ | Simple-ops surface reviewed: source digest, intent lookup endpoint, and ERP wiring diff | ~740 |
| #23614 | 7:34 PM | ○ | Simple-ops backend tests stall on the first test; blueprint was registered only once after all | ~394 |
| #23596 | 7:32 PM | ○ | Second run of the simple-ops fix script likely registers simple_ops_bp twice | ~309 |
| #23595 | " | ● | gas_simple_ops routes fixed: capability decorator, blueprint registered, business-timezone dates | ~368 |
| #23580 | " | ○ | Gas blueprint registration gate and how the sales-import history pipeline treats identity and provenance | ~662 |
| #23576 | " | ○ | gas_simple_ops blueprint not yet registered, and the role matrix confirms funcionario lacks dealer_management | ~536 |
| #23546 | 7:31 PM | ○ | Quote conversion, HMAC quote tokens, and the order-updates feed in the gas backend | ~459 |
| #23001 | 3:14 PM | ○ | Gás ACBr egress allowlist permits only GET on /certificado and /nfce, and tokens are scoped to nfce only | ~443 |
| #22996 | 3:13 PM | ○ | Gás fiscal readiness gates, catalog API routes, and auto-unapproval of the catalog on product edit | ~605 |
| #22990 | 3:12 PM | ○ | Gás perimeter blocks the legacy /fiscal certificate upload, and the Oct 9 sandbox check also shows the NFC-e configuration missing | ~568 |
| #22987 | " | ○ | Gás vertical scopes the legacy /fiscal routes by tenant, and several ACBr/CSC endpoints are CSRF-exempt | ~426 |
| #22984 | " | ○ | Gás fiscal-setup readiness is hardcoded to not-ready, saving forces homologation, and A1 upload only warns on a CNPJ mismatch | ~499 |

### Oct 13, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #24352 | 11:07 AM | ✓ | SHA-256 hashes captured for the CSP fix candidate; git diff --check is clean | ~249 |
| #24351 | " | ○ | Security-header tests cover four CSP cases; a second app-level after_request hook exists | ~406 |
| #24347 | 11:06 AM | ⚷ | Legacy source download test pins the sandbox CSP after the middleware fix | ~348 |
| #24330 | 11:04 AM | ○ | Where the overwritten sandbox CSP is set, and how the legacy archive test fixture is built | ~462 |
| #24315 | 11:02 AM | ⚷ | The global after_request hook overwrites every CSP, so downloads never get a sandbox policy | ~425 |
| #24311 | 11:01 AM | ○ | Content-Security-Policy is set in one global place: app/security.py | ~245 |
</claude-mem-context>