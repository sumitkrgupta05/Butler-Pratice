# Butler Practice — Salesforce PDF Butler & SIGN Butler V2

A practical Salesforce DX workspace and reference blueprint for building end-to-end **document generation** and **electronic signature automation** in Salesforce using **PDF Butler (`cadmus_core`)** and **SIGN Butler V2 (`cadmus_sign2`)**.

This repository captures a verified Opportunity NDA workflow—from AppExchange installation, Permission Set cloning, lightweight `.docx` templating, and SOQL Data Sources to `Sign_request__c` execution, cryptographic `Audit_Trail__c` logging, and reliable email delivery.

---

## End-to-End Architecture

```mermaid
flowchart LR
    Opp["Opportunity + Primary OpportunityContactRole"] --> UI["LC_PreviewComponent (VIEW_THEN_SAVE)"]
    UI -->|Preview| PB["PDF Butler (cadmus_core)"]
    UI -->|Run Pack| Pack["Opportunity NDA Pack"]
    Pack --> PB
    PB -->|"SOQL Data Sources + .docx + SIGN_PLACEHOLDER"| PDF["Merged NDA PDF (Saved to Files)"]
    Pack -->|"AFTER: Actionable_SignButlerSilent"| SB["SIGN Butler V2 (cadmus_sign2)"]
    SB -->|"Sign_request__c + Audit_Trail__c"| Email["Signing Link Email"]
    Email -->|"Customer Signs in Browser"| Signed["*_signed.pdf Saved to Opportunity Files"]
```

---

## Key Documentation & Assets

| File | Description |
| :--- | :--- |
| [`docs/PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md`](docs/PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md) | Complete step-by-step setup guide: package installs, Permission Sets, Trusted URLs, `[[!...]]` & `SIGN_PLACEHOLDER` Word templating, Data Sources, Doc Configs, Sign Request Templates, Packs/Actionables, `LC_PreviewComponent` wiring, SPF/DKIM/DMARC email delivery, troubleshooting table, and an 8-step End-to-End Testing Guide. |
| [`docs/BUTLER_OBJECTS_AND_USE_CASES.md`](docs/BUTLER_OBJECTS_AND_USE_CASES.md) | Schema deep dive into all core `cadmus_core` and `cadmus_sign2` custom objects plus 5 joint enterprise automation scenarios (Quote-to-Cash, Mutual NDA, HR Onboarding Pack, Field Service Mobile Sign-Off, and Chained Contracts). |
| [`docs/Test_NDA_Agreement.docx`](docs/Test_NDA_Agreement.docx) | Lightweight `.docx` NDA template authored with `[[!...]]` merge tags and `[[!SIGN_PLACEHOLDER_1!]]` (with font embedding disabled to stay well within license size limits). |

---

## What Was Built & Verified

* **Managed Packages:** PDF Butler Winter 26 v1.4 (`cadmus_core`) & SIGN Butler V2 Summer 26 v1.5 (`cadmus_sign2`)
* **Deterministic Signer Resolution:** `DS_Opportunity_Details` (`Opportunity`) and `DS_Signer_PrimaryContact` (`OpportunityContactRole WHERE IsPrimary = true LIMIT 1`)
* **Word Template & Dynamic Filenames:** `NDA Agreement` (`Main Word Document`) with `SIGN_PLACEHOLDER` ConfigType and dynamic `TITLE` tags (`NDA - [[!ACC_NAME!]] - [[!OPP_NAME!]]`)
* **Automated Signing Pipeline:** `Opportunity NDA Pack` + `Send_NDA_For_Signature` Actionable (`cadmus_sign2.Actionable_SignButlerSilent`) tied to `NDA_Sign_Template` (`Opportunity__c` lookup on `Sign_request__c`)
* **Lightning UX:** `cadmus_core:LC_PreviewComponent` with `deliveryTypeOverwrite = VIEW_THEN_SAVE` and `packDocConfigs` for preview-before-save + 1-click send

---

## Repository Structure

```text
.
├── config/
│   └── project-scratch-def.json                    # Scratch org definition
├── docs/
│   ├── BUTLER_OBJECTS_AND_USE_CASES.md             # Object architecture & 5 business scenarios
│   ├── PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md # Full implementation & E2E testing guide
│   └── Test_NDA_Agreement.docx                     # Sample NDA Word merge template
├── force-app/                                      # Default SFDX package directory
├── manifest/
│   └── package.xml                                 # Metadata retrieval manifest (API v68.0)
├── scripts/
│   ├── apex/hello.apex                             # Sample anonymous Apex script
│   └── soql/account.soql                           # Sample SOQL query script
├── package.json                                    # LWC linting, Jest & Prettier tooling
└── sfdx-project.json                               # Salesforce DX project config (API v68.0)
```

---

## Prerequisites & Local Tooling

* **Salesforce CLI (`sf`)** and an authorized Salesforce Developer Edition or Sandbox org (project targets API `v68.0`)
* **AppExchange Packages** installed in the target org: **PDF Butler** (`cadmus_core`) and **SIGN Butler V2** (`cadmus_sign2`)
* **Optional Node Tooling** (for formatting/linting local SFDX files):

```bash
npm install
npm run prettier:verify
npm run lint
npm test
```

---

## Security & Email Notes

* **No Credentials Committed:** Local PDF Butler registration files and credential screenshots (`img/`, `docs/Pdf_Butler_Reg_Mail.pdf`) are excluded via `.gitignore`.
* **Email Deliverability:** For reliable Inbox delivery (especially to `@gmail.com` signers), avoid sending `From: @gmail.com` through standard Salesforce servers; use a verified company-domain Organization-Wide Email Address with **DKIM / SPF / DMARC** (or an authenticated `cadmus_sign2.IEmailSender` integration). See Section 7.3 of [`docs/PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md`](docs/PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md) for details.
