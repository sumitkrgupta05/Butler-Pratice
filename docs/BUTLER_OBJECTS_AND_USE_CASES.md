# PDF Butler & SIGN Butler: Objects Architecture, Usage Guide & Best Implementation Scenarios

This document provides a comprehensive reference of all critical custom objects across **PDF Butler** (`cadmus_core`) and **SIGN Butler** (`cadmus_sign2`), including their schema purpose, field interactions, best-practice configuration techniques, and real-world implementation use cases.

---

## Table of Contents
1. [Section 1: PDF Butler (`cadmus_core`) Object Architecture](#section-1-pdf-butler-cadmus_core-object-architecture)
   - [1.1 Core Concept & Engine Architecture](#11-core-concept--engine-architecture)
   - [1.2 Key Objects Directory](#12-key-objects-directory)
   - [1.3 Object Deep Dives](#13-object-deep-dives)
     - [Doc Config (`cadmus_core__Doc_Config__c`)](#1-doc-config-cadmus_core__doc_config__c)
     - [Data Source (`cadmus_core__Data_Source__c`)](#2-data-source-cadmus_core__data_source__c)
     - [DocConfig Datasource (`cadmus_core__DocConfig_Datasource__c`)](#3-docconfig-datasource-cadmus_core__docconfig_datasource__c)
     - [Actionable (`cadmus_core__Actionable__c`)](#4-actionable-cadmus_core__actionable__c)
     - [PDF Butler Pack (`cadmus_core__Pack__c`) & Pack DocConfig (`cadmus_core__Pack_DocConfig__c`)](#5-pdf-butler-pack-cadmus_core__pack__c--pack-docconfig)
     - [Cadmus Property (`cadmus_core__Cadmus_Property__c`)](#6-cadmus-property-cadmus_core__cadmus_property__c)
   - [1.4 Best Practices for PDF Butler](#14-best-practices-for-pdf-butler)
2. [Section 2: SIGN Butler (`cadmus_sign2`) Object Architecture](#section-2-sign-butler-cadmus_sign2-object-architecture)
   - [2.1 Core Concept & Signature Engine](#21-core-concept--signature-engine)
   - [2.2 Key Objects Directory](#22-key-objects-directory)
   - [2.3 Object Deep Dives](#23-object-deep-dives)
     - [Sign Request (`cadmus_sign2__Sign_request__c`)](#1-sign-request-cadmus_sign2__sign_request__c)
     - [Sign Request Template (`cadmus_sign2__Sign_request_template__c`)](#2-sign-request-template-cadmus_sign2__sign_request_template__c)
     - [Stakeholder (`cadmus_sign2__Stakeholder__c`)](#3-stakeholder-cadmus_sign2__stakeholder__c)
     - [Audit Trail (`cadmus_sign2__Audit_Trail__c`)](#4-audit-trail-cadmus_sign2__audit_trail__c)
     - [Branding (`cadmus_sign2__Branding__c`)](#5-branding-cadmus_sign2__branding__c)
     - [Chained SIGN Request (`cadmus_sign2__Chained_SIGN_Request__c`)](#6-chained-sign-request-cadmus_sign2__chained_sign_request__c)
     - [Batch Job (`cadmus_sign2__Batch_Job__c`)](#7-batch-job-cadmus_sign2__batch_job__c)
   - [2.4 Best Practices for SIGN Butler](#24-best-practices-for-sign-butler)
3. [Section 3: High-Value Joint Implementation Scenarios](#section-3-high-value-joint-implementation-scenarios)
   - [Scenario A: B2B Quote-to-Cash & Closed-Won Automation](#scenario-a-b2b-quote-to-cash--closed-won-automation)
   - [Scenario B: One-Click Mutual NDA with Multi-Party Signing](#scenario-b-one-click-mutual-nda-with-multi-party-signing)
   - [Scenario C: HR Employee Offer Letter & Multi-Document Onboarding Pack](#scenario-c-hr-employee-offer-letter--multi-document-onboarding-pack)
   - [Scenario D: Field Service On-Site Mobile Work Order Sign-Off](#scenario-d-field-service-on-site-mobile-work-order-sign-off)
   - [Scenario E: Chained Contract Execution (Master Agreement followed by SOW)](#scenario-e-chained-contract-execution-master-agreement-followed-by-sow)

---

# Section 1: PDF Butler (`cadmus_core`) Object Architecture

## 1.1 Core Concept & Engine Architecture
PDF Butler is a document generation platform built natively on Salesforce. Rather than relying on rigid HTML-to-PDF code or proprietary styling tools, PDF Butler separates template presentation from business logic:
* **Presentation**: Authored directly in Microsoft Word (`.docx`) or Microsoft Excel (`.xlsx`), supporting native typography, tables, headers/footers, and styling.
* **Data Retrieval**: Controlled via Salesforce custom objects (`Data Source`) executing optimized SOQL or object lookups.
* **Configuration**: Managed within the `Doc Config` object, which compiles templates, queries, and delivery options into deployable document workflows.

```mermaid
flowchart LR
    A[Salesforce Record] --> B[Doc Config]
    B --> C[Data Source 1: Main Record]
    B --> D[Data Source 2: Child Line Items]
    B --> E[Data Source 3: Related Signers]
    B --> F[MS Word / Excel Template]
    F --> G[PDF Butler Rendering Engine]
    G --> H[Actionable: Sign / Email / Store]
```

---

## 1.2 Key Objects Directory

| Object Label | API Name | Primary Role |
| :--- | :--- | :--- |
| **Doc Config** | `cadmus_core__Doc_Config__c` | Primary configuration record defining the document template, output format, and delivery options. |
| **Data Source** | `cadmus_core__Data_Source__c` | Reusable data queries (SOQL, Single Record, Related Lists) extracting merge values from Salesforce. |
| **DocConfig Datasource** | `cadmus_core__DocConfig_Datasource__c` | Junction object connecting Data Sources to a Doc Config in defined execution hierarchy. |
| **Actionable** | `cadmus_core__Actionable__c` | Defines post-generation execution (e.g., send via SIGN Butler, email attachment, trigger Flow). |
| **PDF Butler Pack** | `cadmus_core__Pack__c` | Master container combining multiple individual Doc Configs into one stitched PDF packet. |
| **Pack DocConfig** | `cadmus_core__Pack_DocConfig__c` | Child record controlling the sequence and conditional inclusion of a Doc Config in a Pack. |
| **Cadmus Property** | `cadmus_core__Cadmus_Property__c` | Global configuration parameters, API endpoints, and regional conversion settings. |

---

## 1.3 Object Deep Dives

### 1. Doc Config (`cadmus_core__Doc_Config__c`)

* **What It Is**: The heart of PDF Butler. Every document generated (Quote, Invoice, Contract, NDA) corresponds to a Doc Config record.
* **Key Fields**:
  * `cadmus_core__CustomerDocumentConfigId__c`: Unique external key used to migrate configurations across environments (Dev $\rightarrow$ UAT $\rightarrow$ Prod) without losing references.
  * `cadmus_core__Delivery_option__c`: Picklist specifying default generation behavior (e.g., Download, Email, Actionable, Attach to Record).
  * `cadmus_core__Document_Title__c`: Dynamic naming formula for the generated PDF (e.g., `Quote - {!Opportunity.Name} - {!TODAY()}`).
  * `cadmus_core__Rewrite_SOQL_From_DS_Fields__c`: Optimization flag ensuring only fields explicitly tagged in the Word document are fetched in SOQL queries.
* **How to Use**:
  1. Create a record specifying the primary sObject (e.g., `Opportunity`).
  2. Upload your authored `.docx` template file into the record.
  3. Attach required Data Sources and Actionables.
* **Best Optimal Way**:
  * Keep `CustomerDocumentConfigId__c` populated with a human-readable convention (e.g., `DOC_OPP_PROPOSAL_V1`).
  * Enable `Rewrite_SOQL_From_DS_Fields__c` to safeguard against Salesforce SOQL governor limits on complex objects.

---

### 2. Data Source (`cadmus_core__Data_Source__c`)

* **What It Is**: Defines how Salesforce fields are queried and exposed to template merge tags.
* **Supported Query Modes**:
  * **SOQL Query**: Precise queries pulling standard and custom fields across relationships (e.g., `SELECT Id, Name, Account.BillingCity FROM Opportunity WHERE Id = '{!Opportunity.Id}'`).
  * **Single Record**: Direct field picker for parent or context records.
  * **Related List / Child Records**: Fetches child collections (e.g., `OpportunityLineItems`, `QuoteLineItems`) to dynamically populate repeating table rows.
* **How to Use**:
  1. Build a Data Source for each entity needed in the document.
  2. Set context criteria using dynamic parameters (e.g., `{!Opportunity.Id}`).
  3. Define field aliases that map directly to merge tags in Word (e.g., `{!LineItems.UnitPrice}`).
* **Best Optimal Way**:
  * Reuse Data Sources across multiple Doc Configs where applicable.
  * Always test SOQL queries independently using Salesforce CLI or Developer Console before linking to production templates.

---

### 3. DocConfig Datasource (`cadmus_core__DocConfig_Datasource__c`)

* **What It Is**: Junction record between `Doc_Config__c` and `Data_Source__c`.
* **Why Used**: A single document often requires data from multiple unrelated sources (e.g., Opportunity details + Current User/Rep details + Account Contact Roles). This object establishes the hierarchy and execution order.
* **Best Optimal Way**: Sequence primary data sources first, followed by child line items and related stakeholders.

---

### 4. Actionable (`cadmus_core__Actionable__c`)

* **What It Is**: The orchestration bridge that determines what happens immediately after PDF Butler generates the document.
* **Key Record Types**:

| Record Type | Purpose | Typical Scenario |
| :--- | :--- | :--- |
| `SIGN_Butler` | Routes generated PDF directly into SIGN Butler for electronic signatures. | Contracts, NDAs, Proposals. |
| `Auto_Email` | Automatically emails the generated PDF to a target contact or user without user prompt. | Sending weekly reports, invoices. |
| `Email_DocConfig` | Opens the standard Salesforce email composer pre-populated with the generated PDF attached. | Sales rep personalizing an outbound email. |
| `Run_Lightning_Flow` | Passes the generated file ID into a Salesforce Flow for custom business logic. | Complex approval or archiving chains. |
| `Run_Class` | Invokes custom Apex post-processing logic. | Custom external integrations. |
| `Upload` | Automatically uploads document into Salesforce Files or external content stores. | Archiving signed or draft documents. |

* **Best Optimal Way**: Pair `SIGN_Butler` record type with an automated trigger (Flow or Quick Action) to establish zero-click or one-click signing pipelines.

---

### 5. PDF Butler Pack (`cadmus_core__Pack__c`) & Pack DocConfig

* **What It Is**: A document assembly engine that compiles multiple distinct Doc Config outputs into a single, seamless PDF.
* **Why Used**: Enterprise proposals frequently consist of variable sections:
  * Section 1: Standard Cover Page
  * Section 2: Dynamic Pricing & Product Table
  * Section 3: Technical Specifications (included only if Product Category = 'Software')
  * Section 4: Legal Terms & Conditions
* **How to Use**:
  1. Create a `Pack__c` record.
  2. Add child `Pack_DocConfig__c` records with sequence ordering.
  3. Configure conditional criteria on child records so specific sections only generate when matching criteria are met.
* **Best Optimal Way**: Use Packs to prevent creating dozens of monolithic Word templates; keep reusable legal pages and cover sheets in separate modular Doc Configs.

---

### 6. Cadmus Property (`cadmus_core__Cadmus_Property__c`)

* **What It Is**: Custom settings / property store managing environment-wide switches, conversion timeouts, API URLs, and licensing keys.
* **Best Optimal Way**: Managed through the **PDF Butler Admin** tab. Do not manually edit raw property records unless instructed by official PDF Butler support.

---

## 1.4 Best Practices for PDF Butler

1. **Author in Native Word Styles**: Use standard Word heading and paragraph styles rather than manual font sizing. PDF Butler converts native Word styles into clean PDF formatting.
2. **Table Design for Line Items**: When creating repeating tables in Word, define the header row with repeat-header enabled and place PDF Butler loop start/end tags on the data row.
3. **Environment Migration**: Migrate configurations using the external ID (`CustomerDocumentConfigId__c`). Avoid hardcoding 15/18-character Salesforce record IDs in templates or Data Sources.

---

# Section 2: SIGN Butler (`cadmus_sign2`) Object Architecture

## 2.1 Core Concept & Signature Engine
SIGN Butler is an electronic signature execution and audit engine designed specifically for Salesforce:
* **Legal Defensibility**: Fully compliant with eIDAS (EU), ESIGN Act (US), UETA, and FDA 21 CFR Part 11.
* **Cryptographic Tamper-Evidence**: Generates a continuous cryptographic MAC (Message Authentication Code) chain tracking every interaction.
* **Native Lifecycle**: Unlike external e-sign tools that store audit logs off-platform, SIGN Butler tracks signers, status changes, and raw audit events directly inside your Salesforce database.

```mermaid
flowchart TD
    A[Doc Config Generates PDF with #SIG01# Tags] --> B[Sign Request Template]
    B --> C[Instantiate Sign Request]
    C --> D[Stakeholder 1: Customer]
    C --> E[Stakeholder 2: Internal Exec]
    D --> F[Signing Ceremony Portal]
    F --> G[Cryptographic Audit Trail Logged]
    G --> H[Final Signed PDF Saved to Salesforce Files]
```

---

## 2.2 Key Objects Directory

| Object Label | API Name | Primary Role |
| :--- | :--- | :--- |
| **Sign request** | `cadmus_sign2__Sign_request__c` | Active runtime record tracking the signing lifecycle of a specific document. |
| **Sign request template** | `cadmus_sign2__Sign_request_template__c` | Reusable blueprint defining signing rules, reminders, expirations, and stakeholder roles. |
| **Stakeholder** | `cadmus_sign2__Stakeholder__c` | Configures individual signers, signing order, authentication methods, and email mappings. |
| **Audit Trail** | `cadmus_sign2__Audit_Trail__c` | Immutable, time-stamped, tamper-proof log of every action (sent, viewed, signed, declined). |
| **Branding** | `cadmus_sign2__Branding__c` | Visual styling settings (logos, brand colors, redirect URLs, legal notices). |
| **Chained SIGN Request** | `cadmus_sign2__Chained_SIGN_Request__c` | Connects sequential document signatures (e.g., sign Document A $\rightarrow$ trigger Document B). |
| **Batch Job** | `cadmus_sign2__Batch_Job__c` | Manages bulk sign requests across hundreds or thousands of records simultaneously. |

---

## 2.3 Object Deep Dives

### 1. Sign Request (`cadmus_sign2__Sign_request__c`)

* **What It Is**: The primary operational object created each time a document is sent out for signature.
* **Key Fields**:
  * `cadmus_sign2__Status__c`: Primary lifecycle picklist (`Draft`, `Sent`, `Signed`, `Declined`, `Expired`, `Canceled`).
  * `cadmus_sign2__Signed__c`: Count of completed signatures.
  * `cadmus_sign2__Total_Nr_of_Signers__c`: Total number of required signers.
  * `cadmus_sign2__Signed_VS_Total_Nr_of_Signers__c`: Formula field displaying progress (e.g., `1 / 2`).
  * `cadmus_sign2__Expiry_Date__c`: Automatically calculated cutoff timestamp.
  * `cadmus_sign2__Rejection_reason__c`: Stores feedback if a signer declines to execute.
  * `cadmus_sign2__Account__c` (and custom parent lookups): Connects the signing transaction back to standard business records.
* **How to Use**:
  * Linked to parent records (Opportunity, Quote, Contract) via related lists.
  * Used as the trigger entity for Salesforce record-triggered Flows to update business milestones upon status changes.
* **Best Optimal Way**:
  * Place the `Sign Request` related list directly on the Opportunity or Account record page so sales teams can track signing status in real time.

---

### 2. Sign Request Template (`cadmus_sign2__Sign_request_template__c`)

* **What It Is**: The reusable configuration blueprint linked to a DocConfig Actionable.
* **Why Used**: Standardizes signing behavior across document classes. For example:
  * *Standard NDA*: 1 Signer, expires in 14 days, daily reminder after 3 days.
  * *Enterprise Master Agreement*: 2 Sequential Signers, SMS OTP verification, expires in 30 days.
* **Best Optimal Way**: Maintain standardized templates for each business process rather than building custom signer routing per document.

---

### 3. Stakeholder (`cadmus_sign2__Stakeholder__c`)

* **What It Is**: Defines the participant profiles within a Sign Request Template or active Sign Request.
* **Key Fields**:
  * `cadmus_sign2__Signature_order__c`: Sequential order (e.g., `1` for Customer, `2` for Sales Director).
  * `cadmus_sign2__Email_field__c`, `First_name_field__c`, `Last_name_field__c`: Dynamic field paths pointing to signer details from the primary record or Data Source (e.g., `Contact.Email`).
  * `cadmus_sign2__Sign_method__c`: Allowed signature interaction (Draw, Type, Upload, SMS OTP, itsme, eID).
  * `cadmus_sign2__Suppress_Email__c`: Suppresses outgoing email notifications (essential for in-person signing).
  * `cadmus_sign2__Signer_Witness_Required__c`: Enforces witness verification where legally mandated.
* **How to Use**:
  * Tag index values in your Word template (e.g., `#SIG01_100_200#`) map directly to the Stakeholder with `Signature_order = 1`.
* **Best Optimal Way**:
  * Use dynamic field lookups (`OpportunityContactRole.Contact.Email`) instead of hardcoded addresses to ensure complete automation.

---

### 4. Audit Trail (`cadmus_sign2__Audit_Trail__c`)

* **What It Is**: The forensic security backbone. For every action taken by an admin or external signer, an immutable audit record is committed.
* **Key Fields**:
  * `cadmus_sign2__action__c`: Action type (`Created`, `Sent`, `Email Opened`, `Document Viewed`, `Signed`, `Declined`).
  * `cadmus_sign2__remoteIP__c`: Public IP address of the signer.
  * `cadmus_sign2__headers__c`: Full browser User-Agent string, device type, and geolocation metadata.
  * `cadmus_sign2__Mac__c` & `Previous_Audit_Trail_Mac__c`: Cryptographic hash chain verifying no records in the audit sequence have been tampered with or deleted.
* **Best Optimal Way**:
  * Keep audit trail generation automated. Upon completion, SIGN Butler compiles an "Audit Certificate" and attaches it directly to the parent Salesforce record.

---

### 5. Branding (`cadmus_sign2__Branding__c`)

* **What It Is**: Controls the UI theme of the signing ceremony web portal.
* **Key Settings**:
  * Company Logo URL, Primary Accent Color, Navigation Buttons.
  * `cadmus_sign2__End_signing_redirect_URL__c`: Custom redirect URL after a customer finishes signing (e.g., directing them to an onboarding welcome page or payment portal).
* **Best Optimal Way**: Create distinct branding records if your Salesforce org supports multiple subsidiaries, divisions, or brands.

---

### 6. Chained SIGN Request (`cadmus_sign2__Chained_SIGN_Request__c`)

* **What It Is**: Manages document dependencies.
* **Why Used**: Certain legal processes require conditional document gating: Signers cannot receive Document B (e.g., Detailed Technical Architecture) until Document A (e.g., NDA) has been signed.
* **How to Use**: Link Request A to Request B. When Request A hits status `Signed`, SIGN Butler automatically launches Request B.

---

### 7. Batch Job (`cadmus_sign2__Batch_Job__c`)

* **What It Is**: Enables mass generation and dispatch of sign requests across multiple records (e.g., distributing updated annual Terms of Service to 2,000 active customer accounts).
* **Best Optimal Way**: Run during off-peak hours and monitor via the standard Salesforce Apex Jobs / Batch Job screen.

---

## 2.4 Best Practices for SIGN Butler

1. **Tag Dimension Optimization**: Always specify pixel dimensions in Word tags (e.g., `#SIG01_100_200#` for 100px height by 200px width). Omitting dimensions can cause signature boxes to scale awkwardly.
2. **Invisible Anchor Formatting**: Style placeholder tags in Word with small font size (e.g., 6pt) or white text color so no text artifacts show behind the rendered signature.
3. **Automate Next Steps**: Always build a Salesforce Flow triggered on `cadmus_sign2__Sign_request__c` when `Status__c = 'Signed'` to immediately update your parent Opportunity, Quote, or Account record.

---

# Section 3: High-Value Joint Implementation Scenarios

The real power of the Butler suite emerges when **PDF Butler** and **SIGN Butler** operate together in an automated pipeline. Below are 5 high-impact, realistic scenarios ready for implementation.

---

### Scenario A: B2B Quote-to-Cash & Closed-Won Automation

* **Business Need**: Sales reps spend hours compiling quotes in Word, emailing PDFs, and waiting on manual signatures, causing deals to stall and reporting delays.
* **Architecture Flow**:
  1. **Trigger**: Sales Rep clicks **"Generate & Send Quote"** Quick Action on the `Opportunity` (or Flow triggers when `StageName = 'Proposal/Price Quote'`).
  2. **PDF Butler Role**:
     * Merges Opportunity fields, Account billing/shipping data, and all `OpportunityLineItem` records into a formatted pricing schedule.
     * Injects `#SIG01_100_200#` at the customer approval line and `#DATE01#` at the date stamp.
  3. **SIGN Butler Role**:
     * Reads `Signer_PrimaryContact` Data Source from `OpportunityContactRole`.
     * Automatically issues a branded signing email with secure link.
  4. **Automated Outcome**:
     * Customer signs on their mobile or desktop browser.
     * SIGN Butler updates `Sign_request__c.Status__c` to `Signed`.
     * A Salesforce Record-Triggered Flow automatically flips the Opportunity stage to **Closed Won**, posts a celebration message to Chatter, and attaches the executed PDF to Salesforce Files.

---

### Scenario B: One-Click Mutual NDA with Multi-Party Signing

* **Business Need**: Legal departments are overwhelmed fielding requests for standard NDAs. Business development needs an instant, self-service NDA workflow.
* **Architecture Flow**:
  1. **Trigger**: Business Dev rep clicks **"Send NDA"** button on an `Account` record.
  2. **PDF Butler Role**:
     * Merges Account Name, Address, and Effective Date into an approved legal template.
     * Places `#SIG01_100_200#` for the Client Executive and `#SIG02_100_200#` for the Internal Legal Officer.
  3. **SIGN Butler Role**:
     * **Sequential Signing Order**:
       * *Step 1*: Email sent to Client Contact.
       * *Step 2*: Only after Client signs, email automatically routes to the Internal Legal Officer.
     * Enforces SMS OTP authentication for the external signer.
  4. **Automated Outcome**:
     * Both signatures captured with complete audit trail.
     * Account field `NDA_Status__c` updates to `Active`, and `NDA_Expiration_Date__c` is calculated for 2 years from today.

---

### Scenario C: HR Employee Offer Letter & Multi-Document Onboarding Pack

* **Business Need**: HR sends offers as multiple disconnected attachments (Offer Letter, Benefits Overview, IP Agreement, Code of Conduct), causing confusion and incomplete paperwork.
* **Architecture Flow**:
  1. **Trigger**: Candidate record moves to `Status = 'Offer Approved'`.
  2. **PDF Butler Role**:
     * Uses `Pack__c` to dynamically assemble 4 documents into one cohesive booklet:
       1. Personalized Offer Letter (with salary and role details).
       2. Standard Benefits Summary.
       3. Confidentiality & IP Assignment Agreement.
       4. Employee Handbook Acknowledgment.
     * Places initial tags (`#INIT01_50_50#`) on handbook pages and signature tag (`#SIG01_100_200#`) on the offer letter and IP agreement.
  3. **SIGN Butler Role**:
     * Routes the complete assembled packet to the candidate.
     * Directs candidate through initialing and signing each required section in a single session.
  4. **Automated Outcome**:
     * Candidate signs. Status updates to `Offer Accepted`.
     * An automated Flow triggers IT provisioning (creating user accounts) and emails the candidate their signed onboarding copy.

---

### Scenario D: Field Service On-Site Mobile Work Order Sign-Off

* **Business Need**: Field technicians completing equipment repairs require immediate customer sign-off on-site before leaving the facility.
* **Architecture Flow**:
  1. **Trigger**: Technician taps **"Complete & Sign Work Order"** in the Salesforce Field Service / Mobile App.
  2. **PDF Butler Role**:
     * Dynamically compiles labor hours, parts consumed from inventory, technician notes, and before/after inspection photos into a work summary report.
     * Generates a sign-off section with `#SIG01_100_200#`.
  3. **SIGN Butler Role**:
     * Utilizes **In-Person Signing Mode** (with `Suppress_Email__c = true`).
     * Instantly presents the signing canvas directly on the technician's mobile tablet.
  4. **Automated Outcome**:
     * Customer inspects the report and signs directly on the tablet screen with finger or stylus.
     * Work Order status sets to `Closed/Approved`, and a copy is automatically emailed to the facility manager.

---

### Scenario E: Chained Contract Execution (Master Agreement followed by SOW)

* **Business Need**: Professional services engagements require a Master Services Agreement (MSA) to be legally executed before a Statement of Work (SOW) can be submitted.
* **Architecture Flow**:
  1. **Trigger**: Engagement initiated from an Opportunity.
  2. **PDF Butler & SIGN Butler Role**:
     * Employs `cadmus_sign2__Chained_SIGN_Request__c`.
     * **Phase 1**: PDF Butler generates the legal MSA $\rightarrow$ SIGN Butler sends to Client Legal.
     * **Phase 2 (Automated Chain)**: As soon as the MSA is signed, SIGN Butler fires the chained request. PDF Butler dynamically compiles the project-specific SOW with milestones and deliverable tables and routes it to the Client Project Sponsor.
  3. **Automated Outcome**:
     * Both contracts are signed in strict compliance with legal governance without manual sales rep follow-up.
     * Opportunity links both signed documents and updates project milestone tracking.

---

## Summary Matrix

| Scenario | Primary Object | PDF Butler Highlights | SIGN Butler Highlights | Downstream Automation |
| :--- | :--- | :--- | :--- | :--- |
| **A. Quote-to-Cash** | `Opportunity` / `Quote` | Repeating Line Items table, discount calculations | Single signer, primary contact mapping | Closed-Won status, ERP sync, Chatter notice |
| **B. Mutual NDA** | `Account` | Standardized legal template, date formulas | 2-stage sequential order, SMS OTP | `NDA_Status__c = 'Active'`, expiration date calculation |
| **C. HR Onboarding** | `Candidate` / `Contact` | `Pack__c` document bundling, multi-page initials | Combined signing ceremony, initial tags (`#INIT01#`) | IT provisioning trigger, HR portal sync |
| **D. Field Service** | `WorkOrder` | Dynamic photos, parts consumed list | In-Person mobile signing, email suppressed | Instant job closeout, inventory adjustment |
| **E. Chained Contracts** | `Opportunity` / `Contract` | Milestone tables, multi-template assembly | Chained Sign Request (MSA $\rightarrow$ SOW) | Legal governance validation, Project kickoff |
