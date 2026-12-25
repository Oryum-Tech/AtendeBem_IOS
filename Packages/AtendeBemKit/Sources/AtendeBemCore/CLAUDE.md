<claude-mem-context>
# Recent Activity

### Oct 3, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #19919 | 1:20 PM | ○ | AIConsentPreferences applies a revocation across scenes via an active-store registry and live UserDefaults reads | ~406 |
| #19897 | 1:15 PM | ○ | App.xcconfig now sets build 1.3.0 (40); the registration test log shows a sandbox failure, not test results | ~530 |
| #19885 | 1:14 PM | ○ | AIConsentPreferences policy version, storage and scope keys; platform targets and trial offer filter | ~493 |
| #19875 | " | ○ | Root view hides content when inactive and resets tabs on context change; LARI classifies failed sends | ~494 |
| #19870 | 1:13 PM | ○ | ProfileAvatarView loads avatars with a context guard and safe image decoding | ~540 |
| #19816 | 1:12 PM | ○ | Agenda report distribution, LARI SSE replies and community avatars are validated strictly and never estimated | ~555 |
| #19814 | " | ○ | Settings has an "Autorizações da LARI" page to view and revoke general-text AI consent | ~333 |
| #19807 | 1:09 PM | ○ | AIConsentPreferences stores versioned general-text consent per user and clinic in UserDefaults | ~451 |
| #19711 | 11:54 AM | ○ | LARI prescription and appointment commands parse queries, then rely on catalog selection and server lookups | ~463 |
| #19697 | " | ○ | LARIExamRequestTask limits, command parsing and send gating | ~553 |
| #19690 | 11:53 AM | ○ | DocumentReview signing: certificate preflight, fresh re-read comparison and no auto-replay; WriteOutcome classifies failures | ~811 |
| #19674 | " | ○ | LARITaskRoute resolves user text to native tasks via pt_BR regex intents, falling back to clarify on ambiguity or negation | ~788 |
| #19649 | " | ○ | ClinicalDocumentSnapshot normalizes prescription, document and exam status/signature, and only authors may sign unsigned documents | ~348 |
| #19629 | 11:52 AM | ○ | LARIExamRequestTask validates exam writes end-to-end and never resends after an uncertain create | ~569 |

### Oct 5, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #21682 | 6:52 PM | ○ | ReportService checks clinic context and period echo; weekly buckets S1–S10 start at "de" | ~563 |
| #21678 | " | ○ | LARI starters show four tasks by default; the prescription shortcut cannot override allergy alerts | ~680 |
| #21675 | " | ○ | Community feature endpoints and missing in-app report/block controls in the visible search | ~561 |
| #21668 | " | ○ | LARI task picker search uses pt-BR accent-folded aliases, and tasks are tied to the clinic context | ~626 |
| #21666 | " | ○ | ReportingPeriod presets send de/ate days in the clinic time zone; admin is not a clinical role | ~393 |
| #21665 | " | ○ | LARI audio and exam-request limits, plus the non-atomic signing preflight | ~680 |
| #21659 | 6:51 PM | ○ | Report and team-chat API contracts in the native app | ~515 |
| #21653 | " | ○ | Native consultation flow: exit protection, session-only drafts and SOAP assistant merge rules | ~556 |
| #21649 | " | ○ | Team chat, the More menu and clinic switching are scoped to the active clinic and its permissions | ~641 |
| #21644 | " | ○ | Native role-to-permission matrix in User (Models.swift) and report/chat gating | ~574 |
| #21634 | " | ○ | Patient detail sections, permission gates and API endpoints in the native iOS app | ~533 |
| #21627 | " | ○ | Public plan catalog (2026-10-03 snapshot) and how the native client validates plans | ~449 |
| #21624 | " | ○ | Native sign-up calls GET planos and POST onboarding on the production API | ~299 |
| #21623 | " | ○ | Native signing eligibility rules per document type and LARI route permissions | ~557 |
| #21612 | " | ○ | Document signing and note confirmation check freshness first and never replay writes | ~589 |
| #21611 | " | ○ | LARI task catalog: 11 routes chosen only from user text, each gated by a role permission | ~478 |
| #21603 | 6:50 PM | ○ | Native sign-up offers only plans with at least 14 trial days and no card required | ~473 |
| #21545 | 6:29 PM | ○ | Clinical data access derives from seven care roles; only medico and dentista may prescribe | ~362 |
| #21543 | " | ○ | Hoje tab (TodayView) assembles its sections by permission and refreshes the agenda every 30 s | ~538 |
| #21541 | " | ○ | AtendeBem iOS auth internals: Keychain item, POST auth/login with MFA, and loadContext checks | ~568 |
| #21260 | 5:49 PM | ○ | iOS evolution detail already labels adendos; remote serializer has tipo but no origin reference | ~365 |
| #21163 | 5:43 PM | ✓ | Laudo evidence for the 20:29Z heartbeat saved: no drift, and every svc-tiss and webapp laudo file is untracked | ~566 |
| #21139 | 5:42 PM | ○ | Agenda and medicines analysis for the 20:29Z heartbeat: all changes are local, and iOS gaps on encaixe and the A2 adendo | ~780 |
| #21134 | " | ○ | iOS RegistrationClient: one-shot POST /onboarding with matching local checks and no automatic retry | ~594 |
| #21132 | " | ○ | Prontuário evidence saved: no drift since the 20:29Z snapshot, and evolution-signing files also missing from the remote | ~468 |
| #21117 | 5:41 PM | ○ | iOS APIClient.pdf() returns only the PDF bytes, so iOS cannot see whether a PDF was signed | ~321 |
| #21116 | " | ○ | iOS evolution drafts use a server-side versioned draft endpoint, and document signing posts to {kind}/{id}/assinar | ~333 |
| #21115 | " | ○ | iOS Evolution model reads `assinado` only as a yes/no flag and has no specialty-record fields; new evolutions are always type "evolucao" | ~341 |
| #21101 | " | ○ | iOS confirms evolutions without a digital signature and leaves the appointment status unchanged | ~435 |
| #21095 | " | ○ | iOS APIClient auth flow: login may return an MFA ticket, writes are never replayed on 401, and raw() drops response headers | ~548 |
| #21093 | " | ○ | iOS Transport exposes HTTPURLResponse, but nothing reads x-assinatura-embarcada or calls convênio laudo endpoints | ~342 |
| #21076 | " | ○ | iOS lacks evolution signing, adendo and specialty-record support; Patient model already has cpfMascarado and endereco | ~343 |
| #21065 | 5:40 PM | ○ | iOS reschedule and create-appointment paths have weaker guards than AppointmentService.perform | ~288 |
| #21062 | " | ○ | iOS AppointmentService guards writes, WriteOutcome marks unclear failures uncertain, and APIClient reads the problem detail only for some statuses | ~775 |
| #21031 | " | ○ | iOS reschedule cannot send encaixe or read the 409 motivo, unlike the webapp remarcacao layer | ~440 |
| #20981 | 5:39 PM | ○ | iOS document signing checks the doctor's certificate first, and "laudo" in iOS only means exam reports | ~320 |
| #20915 | 5:37 PM | ○ | Withdrawing LARI chat AI consent cancels any in-flight send; new chats discard audio | ~454 |
| #20912 | " | ⚷ | LARI deletes the local audio file before uploading it, and keys AI chat consent by user and clinic | ~434 |
| #20906 | " | ○ | iOS agenda can only request appointment confirmation; LARI prescriptions create a verified draft with a single POST | ~604 |
| #20902 | " | ○ | iOS has no agenda fitting/reduction support and no A2 addendum model; LARI controlled prescriptions only allow C1/C4/C5 | ~507 |
| #20676 | 4:09 PM | ○ | iOS role permissions come from papeis, and a reviewed transcript only appends to the local consultation draft | ~522 |
| #20659 | 4:06 PM | ○ | iOS networking runs on an ephemeral, no-redirect transport and never replays AI calls after a 401 | ~626 |
| #20640 | 4:05 PM | ○ | AtendeBemKit package layout and where key types live | ~320 |
| #20452 | 2:36 PM | ○ | svc-prontuario registros-da-consulta read and link rules, and iOS Evolution model gaps | ~675 |

### Oct 12, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #23797 | 7:37 PM | ⚷ | iOS AppleTransactionReceipt finishes a transaction only after confirmed delivery and propagation; billing logs redact bodies and secrets | ~467 |
| #23783 | 7:36 PM | ○ | iOS AppleBilling checks signed-transaction JWS shape; identity and billing logs redact assertion headers | ~410 |
| #23626 | 7:31 PM | ○ | iOS AccountDeletion models mirror the svc-identidade deletion contract; disk is at 98% with 5.2Gi free | ~640 |
| #23586 | 7:30 PM | ◆ | iOS AtendeBemKit gains Apple billing and account-deletion API calls, plus subscription-gated app phases | ~850 |
</claude-mem-context>