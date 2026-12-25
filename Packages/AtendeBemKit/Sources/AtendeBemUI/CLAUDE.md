<claude-mem-context>
# Recent Activity

### Oct 3, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #19915 | 1:19 PM | ○ | AtendeBem Brand design tokens: green #0ABF77 and blue #3B82F6, with an AA-safe adaptive accent | ~360 |
| #19902 | 1:16 PM | ○ | Consent notice names the AI providers and remembers only general text; signup requires a confirmed 14-day no-card trial | ~547 |
| #19896 | 1:15 PM | ○ | AtendeBem project.yml build configuration: team, generated Info.plist, encryption flag and test targets | ~435 |
| #19893 | " | ○ | MoreView feature menu is role-gated and the app has no patient-portal screen | ~429 |
| #19885 | 1:14 PM | ○ | AIConsentPreferences policy version, storage and scope keys; platform targets and trial offer filter | ~493 |
| #19875 | " | ○ | Root view hides content when inactive and resets tabs on context change; LARI classifies failed sends | ~494 |
| #19870 | 1:13 PM | ○ | ProfileAvatarView loads avatars with a context guard and safe image decoding | ~540 |
| #19819 | " | ○ | AppState context resets invalidate session stores, and the AI consent store reloads only in Settings | ~530 |
| #19816 | 1:12 PM | ○ | Agenda report distribution, LARI SSE replies and community avatars are validated strictly and never estimated | ~555 |
| #19814 | " | ○ | Settings has an "Autorizações da LARI" page to view and revoke general-text AI consent | ~333 |
| #19807 | 1:09 PM | ○ | AIConsentPreferences stores versioned general-text consent per user and clinic in UserDefaults | ~451 |
| #19803 | 1:08 PM | ● | LARIChatView send gating now reads the stored general-text consent instead of a local flag | ~489 |
| #19800 | " | ○ | WelcomeView links to the new RegistrationView; LARI general-text AI consent is remembered per user, clinic and device | ~573 |
| #19790 | 1:07 PM | ○ | AtendeBem registration wiring and release evidence for the LARI continuity increment | ~474 |
| #19702 | 11:54 AM | ○ | scripts/release_ios.py: guarded build-number reservation, archive validation and separate delivery | ~605 |
| #19696 | " | ○ | atendebem-svc-exames signs requisitions via the svc-receituario vault, keeps signing and sending as separate events, and signatures are idempotent | ~800 |
| #19683 | 11:53 AM | ○ | LARIChatView send pipeline: consent gating, stale-operation guards and no auto-resend after an uncertain send | ~688 |
| #19673 | " | ○ | LARITaskProgress maps each LARI task route to read-only status cards with attention and working flags | ~657 |
| #19654 | " | ○ | LARIChatView edits verified in place; chat also enforces safe citation links and context-change task wipe | ~388 |
| #19652 | " | ○ | AtendeBem iOS release state: build 1.3.0 (39) archived, last confirmed TestFlight delivery is build 36 | ~375 |
| #19650 | " | ○ | PatientDetailView splits clinical, exam-only and administrative sections by role | ~380 |
| #19648 | " | ○ | OperationalQueueView gates on canReadAgenda; RequestAppointmentConfirmationView revalidates patient per context before requesting confirmation | ~407 |
| #19646 | 11:52 AM | ◆ | LARIChatView adds task search, "Para continuar" filter, clarify-to-catalog button and role-gated task cards | ~519 |
| #19642 | " | ○ | OperationalQueueView and PatientDetailView live in multi-view files, not standalone files | ~157 |
| #19623 | " | ○ | LARITaskSessionStore dedupes requests and gates "start another" on confirmed, non-uncertain outcomes | ~470 |

### Oct 5, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #21760 | 8:13 PM | ○ | RegistrationOfferLabel builds the in-app trial text from the live plan catalog | ~270 |
| #21730 | 8:09 PM | ○ | Onboarding copy in the app that backs the store trial and team claims | ~430 |
| #21272 | 8:03 PM | ○ | iOS evolution views avoid false conclusions, keep legacy text, and never auto-save LARI or assistant output | ~631 |
| #21688 | 6:53 PM | ○ | Parity matrix: key web routes still Partial or Planned; RootView phase states | ~579 |
| #21682 | 6:52 PM | ○ | ReportService checks clinic context and period echo; weekly buckets S1–S10 start at "de" | ~563 |
| #21678 | " | ○ | LARI starters show four tasks by default; the prescription shortcut cannot override allergy alerts | ~680 |
| #21675 | " | ○ | Community feature endpoints and missing in-app report/block controls in the visible search | ~561 |
| #21668 | " | ○ | LARI task picker search uses pt-BR accent-folded aliases, and tasks are tied to the clinic context | ~626 |
| #21665 | " | ○ | LARI audio and exam-request limits, plus the non-atomic signing preflight | ~680 |
| #21662 | 6:51 PM | ○ | Clinical timeline uses GET pacientes/:id/ficha with type filters and partial-source warnings | ~536 |
| #21659 | " | ○ | Report and team-chat API contracts in the native app | ~515 |
| #21657 | " | ○ | LARI medicines and package-insert lookup is catalog metadata only, with no full ANVISA insert text | ~588 |
| #21654 | " | ⚷ | LARI audio transcription requires two consents, sends audio to Gemini and deletes local audio | ~568 |
| #21653 | " | ○ | Native consultation flow: exit protection, session-only drafts and SOAP assistant merge rules | ~556 |
| #21649 | " | ○ | Team chat, the More menu and clinic switching are scoped to the active clinic and its permissions | ~641 |
| #21648 | " | ○ | LARIChatView task history is scoped to the current clinic context and route permissions | ~592 |
| #21646 | " | ○ | Document signing flow: prescription signing triggers delivery, exam sending requires ICP-Brasil, PDFs stay in memory | ~615 |
| #21645 | " | ○ | LARIChatView: consent-gated free chat, no resend on uncertain replies, and safe citation links | ~574 |
| #21644 | " | ○ | Native role-to-permission matrix in User (Models.swift) and report/chat gating | ~574 |
| #21641 | " | ○ | Build 39/40 feedback log: LARI consent scope, Meu Prontuário limits and four open TestFlight reports | ~588 |
| #21637 | " | ○ | Native Agenda: day, list and week modes with different refresh policies per mode | ~583 |
| #21635 | " | ○ | Today screen clinical shortcuts: four permission-gated actions with a single destination owner | ~520 |
| #21634 | " | ○ | Patient detail sections, permission gates and API endpoints in the native iOS app | ~533 |
| #21629 | " | ○ | Today screen polls the agenda every 30 seconds and adapts its sections to role and widget settings | ~463 |
| #21625 | " | ○ | Main tabs are driven by WorkspacePreferences, use a sidebar-adaptable style and hide content when the app is inactive | ~431 |
| #21624 | " | ○ | Native sign-up calls GET planos and POST onboarding on the production API | ~299 |
| #21613 | " | ○ | Native navigation map: Today, Agenda, Patients and Clinical Timeline routes | ~805 |
| #21603 | 6:50 PM | ○ | Native sign-up offers only plans with at least 14 trial days and no card required | ~473 |
| #21545 | 6:29 PM | ○ | Clinical data access derives from seven care roles; only medico and dentista may prescribe | ~362 |
| #21543 | " | ○ | Hoje tab (TodayView) assembles its sections by permission and refreshes the agenda every 30 s | ~538 |
| #21541 | " | ○ | AtendeBem iOS auth internals: Keychain item, POST auth/login with MFA, and loadContext checks | ~568 |
| #21529 | 6:28 PM | ○ | AtendeBem iOS session handling: Keychain credentials, restore at launch, and checkSession(after:) after failures | ~547 |
| #21441 | 6:08 PM | ○ | How the signed-out flow and the in-app privacy disclosures are built | ~583 |
| #21433 | 6:07 PM | ○ | Pre-login screens live in AtendeBemUI, with a duplicate PrivacySupportView.swift at the repo root | ~281 |
| #21267 | 5:49 PM | ✓ | iOS prontuário already shows signed, draft, late and adendo states; two native files added to capture | ~498 |
| #21260 | " | ○ | iOS evolution detail already labels adendos; remote serializer has tipo but no origin reference | ~365 |
| #21256 | " | ○ | Evolution serializer is the single read path, and iOS timeline has no adendo label | ~575 |
| #21139 | 5:42 PM | ○ | Agenda and medicines analysis for the 20:29Z heartbeat: all changes are local, and iOS gaps on encaixe and the A2 adendo | ~780 |
| #21132 | " | ○ | Prontuário evidence saved: no drift since the 20:29Z snapshot, and evolution-signing files also missing from the remote | ~468 |
| #21101 | 5:41 PM | ○ | iOS confirms evolutions without a digital signature and leaves the appointment status unchanged | ~435 |
| #21099 | " | ○ | iOS ConsultationView reaches patient data through navigation links, with no quick patient-details sheet | ~338 |
| #21097 | " | ○ | iOS PatientAdditionalDetails shows emergency contact, registration, address and convênio, and gates clinical fields by role | ~383 |
| #21094 | " | ○ | iOS RegistrationOfferLabel reads trial terms from the public plans catalog instead of hard-coding them | ~270 |
| #21093 | " | ○ | iOS Transport exposes HTTPURLResponse, but nothing reads x-assinatura-embarcada or calls convênio laudo endpoints | ~342 |
| #21076 | " | ○ | iOS lacks evolution signing, adendo and specialty-record support; Patient model already has cpfMascarado and endereco | ~343 |
| #21065 | 5:40 PM | ○ | iOS reschedule and create-appointment paths have weaker guards than AppointmentService.perform | ~288 |
| #21062 | " | ○ | iOS AppointmentService guards writes, WriteOutcome marks unclear failures uncertain, and APIClient reads the problem detail only for some statuses | ~775 |
| #21031 | " | ○ | iOS reschedule cannot send encaixe or read the 409 motivo, unlike the webapp remarcacao layer | ~440 |
| #20916 | 5:37 PM | ○ | iOS privacy and clinical-safety screens state offline, sharing, AI-summary and medication limits | ~457 |
| #20915 | " | ○ | Withdrawing LARI chat AI consent cancels any in-flight send; new chats discard audio | ~454 |
| #20914 | " | ○ | The iOS in-app privacy screen discloses Anthropic and Gemini processing and links to the atendebem.io legal pages | ~406 |
| #20912 | " | ⚷ | LARI deletes the local audio file before uploading it, and keys AI chat consent by user and clinic | ~434 |
| #20906 | " | ○ | iOS agenda can only request appointment confirmation; LARI prescriptions create a verified draft with a single POST | ~604 |
| #20902 | " | ○ | iOS has no agenda fitting/reduction support and no A2 addendum model; LARI controlled prescriptions only allow C1/C4/C5 | ~507 |
| #20676 | 4:09 PM | ○ | iOS role permissions come from papeis, and a reviewed transcript only appends to the local consultation draft | ~522 |
| #20668 | 4:07 PM | ○ | LARI task store tests show tasks are deduplicated, survive chat recreation and are wiped at clinic boundaries | ~462 |
| #20659 | 4:06 PM | ○ | iOS networking runs on an ephemeral, no-redirect transport and never replays AI calls after a 401 | ~626 |
| #20652 | " | ○ | LARI chat routes typed commands to task sheets and marks failed sends as uncertain instead of retrying | ~555 |
| #20640 | 4:05 PM | ○ | AtendeBemKit package layout and where key types live | ~320 |
| #20622 | 4:02 PM | ○ | LARI audio capture is stored as protected temp files capped at 15 min and requires two consents | ~473 |
| #20477 | 2:37 PM | ○ | iOS store and onboarding copy have no banned absolute claims; one hard-coded "14 dias" remains | ~486 |

### Oct 12, 2026

| ID | Time | T | Title | Read |
|----|------|---|-------|------|
| #23586 | 7:30 PM | ◆ | iOS AtendeBemKit gains Apple billing and account-deletion API calls, plus subscription-gated app phases | ~850 |
| #23560 | 7:29 PM | ○ | svc-billing contract-test harness needs a real database and a shared docs/api spec; billing assertions are short-lived Ed25519 tokens | ~594 |
| #23549 | " | ○ | How the iOS AccountDeletionView submits a deletion and polls the receipt | ~564 |
| #23525 | 7:28 PM | ○ | iOS StoreKit 2 subscription flow and its server-side reconciliation through the app-review gateway | ~820 |
</claude-mem-context>