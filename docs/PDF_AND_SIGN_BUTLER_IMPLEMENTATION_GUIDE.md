# PDF Butler & SIGN Butler V2: Complete Implementation & Setup Guide

This guide provides the complete, battle-tested blueprint for installing, configuring, integrating, and troubleshooting **PDF Butler (`cadmus_core`)** and **SIGN Butler V2 (`cadmus_sign2`)** in Salesforce—from initial package installation through end-to-end automated e-signature execution.

---

## Table of Contents
1. [Executive Overview](#1-executive-overview)
2. [Prerequisites & Org Preparation](#2-prerequisites--org-preparation)
3. [Step 1: Installing & Configuring PDF Butler (Core)](#3-step-1-installing--configuring-pdf-butler-core)
4. [Step 2: Installing & Configuring SIGN Butler V2](#4-step-2-installing--configuring-sign-butler-v2)
5. [Step 3: Word Template Design & `SIGN_PLACEHOLDER` Setup](#5-step-3-word-template-design--sign_placeholder-setup)
6. [Step 4: End-to-End Integration Configuration](#6-step-4-end-to-end-integration-configuration)
   - [6.0 Sample CRM Data & Why `OpportunityContactRole` Is Used](#60-sample-crm-data--why-opportunitycontactrole-is-used)
   - [6.1 Create Data Sources (SOQL)](#61-create-data-sources-soql)
   - [6.2 Create & Configure Doc Config (Including `Delivery option` & Dynamic `Document Title`)](#62-create--configure-doc-config-including-delivery-option--dynamic-document-title)
   - [6.3 Create Custom Lookup, Sign Request Template & Stakeholder](#63-create-custom-lookup-sign-request-template--stakeholder)
   - [6.4 Create PDF Butler Pack & SIGN Butler Actionable](#64-create-pdf-butler-pack--sign-butler-actionable)
7. [Step 5: Lightning Record Page Setup, Testing & Production Email Delivery](#7-step-5-lightning-record-page-setup-testing--production-email-delivery)
   - [7.1 Wiring `LC_PreviewComponent` on Opportunity (`BASE64` vs `VIEW_THEN_SAVE` vs `FILES`)](#71-wiring-lc_previewcomponent-on-opportunity-base64-vs-view_then_save-vs-files)
   - [7.2 Improving the Sign Request Record Page](#72-improving-the-sign-request-record-page)
   - [7.3 Sending Reliably to Customer `@gmail.com` Inboxes (SPF, DKIM, DMARC & OWA)](#73-sending-reliably-to-customer-gmailcom-inboxes-spf-dkim-dmarc--owa)
8. [End-to-End Testing Guide (Step-by-Step for Any New Tester)](#8-end-to-end-testing-guide-step-by-step-for-any-new-tester)
9. [Troubleshooting & Real-World Gotchas](#9-troubleshooting--real-world-gotchas)
10. [Verified Reference Configuration (`Butler_Dev`)](#10-verified-reference-configuration-butler_dev)
11. [Shareable Implementation Checklist](#11-shareable-implementation-checklist)

---

## 1. Executive Overview

### What Is PDF Butler?
**PDF Butler** (`cadmus_core`) is a Salesforce-native document generation engine that merges Salesforce data into Microsoft Word (`.docx`), Excel (`.xlsx`), or PowerPoint (`.pptx`) templates and converts them to PDF, Word, HTML, or Email outputs.

### What Is SIGN Butler V2?
**SIGN Butler V2** (`cadmus_sign2`) is a Salesforce-native electronic & digital signature engine (compliant with eIDAS, ESIGN Act, UETA, and 21 CFR Part 11). It tracks sign requests, cryptographic audit trails, and signed PDFs directly inside Salesforce Files.

### How They Work Together (End-to-End Workflow)

```mermaid
flowchart TD
    A["Opportunity Record (Salesforce)"] --> B["LC_PreviewComponent / Pack Trigger"]
    B -->|"VIEW_THEN_SAVE (Preview Only)"| C["PDF Butler Cloud Engine"]
    B -->|"Run Pack (Opportunity NDA Pack)"| C
    C --> D["Run SOQL Data Sources (Opportunity + Primary Contact Role)"]
    D --> E["Merge Word Template + SIGN_PLACEHOLDER + TITLE"]
    E --> F["Generated PDF (Dynamic Filename)"]
    F -->|"Delivery = FILES"| G["Save Unsigned PDF to Opportunity Files"]
    F -->|"Actionable (AFTER): Actionable_SignButlerSilent"| H["SIGN Butler V2 Engine"]
    H --> I["Read Sign Request Template + Stakeholder (Order 1)"]
    I --> J["Create Sign_request__c + Audit_Trail__c"]
    J --> K["Send Signing Email (One-Time URL)"]
    K --> L["Customer Opens Link & Signs in Browser"]
    L --> M["Update Status = Finished & Log Signed Audit Trail"]
    M --> N["Save *_signed.pdf to Opportunity Files & Send Confirmation Email"]
```

```mermaid
sequenceDiagram
    autonumber
    actor Rep as Sales Rep (Salesforce)
    participant Opp as Opportunity Record
    participant PB as PDF Butler Engine
    participant SB as SIGN Butler V2 Cloud
    actor Signer as Customer (Email Signer)

    Rep->>Opp: Open "Butler Preview" tab
    Opp->>PB: Preview Doc Config (VIEW_THEN_SAVE)
    PB-->>Rep: Render merged PDF preview (not saved to Files yet)
    Rep->>Opp: Click Pack Button ("Send for Signature")
    Opp->>PB: Execute Pack ("Opportunity NDA Pack")
    PB->>PB: Query Data Sources & inject SIGN_PLACEHOLDER
    PB->>Opp: Save generated PDF to Files
    PB->>SB: Trigger Actionable_SignButlerSilent (AFTER)
    SB->>Opp: Create Sign_request__c + Audit_Trail__c (CREATE_SIGN_REQUEST)
    SB->>Signer: Send signing email ("Please sign your document...")
    Signer->>SB: Open link, give consent, draw/type signature & submit
    SB->>Opp: Update Sign_request__c Status = "Finished" (1/1)
    SB->>Opp: Save "*_signed.pdf" to Files + log Audit_Trail__c
    SB->>Signer: Send completion email ("DOWNLOAD DOCUMENT")
```

---

## 2. Prerequisites & Org Preparation

Complete these Salesforce org settings **before** building workflows:

1. **Email Deliverability:**
   * **Setup → Email → Deliverability** → Set **Access level** to **`All email`** and save.
2. **Verify Admin / Sender User Email:**
   * **Setup → Users → Users → [Your User]**.
   * Check next to **Email**: if a **`Verify`** link is visible, click it and verify via your inbox. Salesforce blocks automated Apex outbound emails (including SIGN Butler emails) from unverified user emails.
3. **Enable Lightning Email Templates & Folders:**
   * **Setup → Feature Settings → Email → Lightning Email Templates** → Enable **Folders and Enhanced Sharing**.
   * *(SIGN Butler V2 ships ready-to-use English templates in the `SignButlerEmails4` folder such as `signerRequestCreated_en` and `signerRequestDownload_en`.)*
4. **Trusted URLs (CSP) & Clickjack Inline Frames:**
   * **Setup → Security → Trusted URLs → New Trusted URL** (replace `eu1` with your chosen region if different):
     * `PdfButler_EU1`: `https://eu1.pdfbutler.com` — **CSP Context:** `All`, enable all directives.
     * `SignButler_EU1`: `https://signv2eu1.pdfbutler.com` — **CSP Context:** `All`, enable all directives.
   * **Setup → Security → Session Settings → Trusted Domains for Inline Frames → Add Domain**:
     * Add your Lightning domain (e.g., `https://<your-domain>.develop.lightning.force.com`), set IFrame Type to **Visualforce Pages**, and save.
5. **Browser Settings (for Admins Building Templates):**
   * Allow **pop-ups and redirects** for your Salesforce Lightning domain.
   * Allow **third-party cookies** for `[*.]pdfbutler.com` and `[*.]force.com` (prevents `Open PDF Butler` login/redirect loops).

---

## 3. Step 1: Installing & Configuring PDF Butler (Core)

### 3.1 AppExchange Installation
1. Go to the **Salesforce AppExchange**, search for **PDF Butler**, and click **Get It Now**.
2. Choose **Install in This Org**.
3. Select **Install for Admins Only** *(Recommended)*.
   * *Why "Install for Admins Only" instead of "All Users"?* It follows Salesforce's Principle of Least Privilege, prevents non-admin profiles from seeing backend configuration tabs (`Doc Config`, `Data Source`, `Actionables`), and aligns with PDF Butler's Permission Set security model. End users receive access later via `PDF Butler User` / `SIGN Butler User` permission sets.
4. Check **"Yes, grant access to these third-party web sites"** and complete installation.

### 3.2 Permission Sets, Connected App & License
Managed package permission sets cannot be edited directly, so clone the admin permission set:
1. **Setup → Users → Permission Sets** → Locate **`PDF Butler Admin`** (`cadmus_core__PDF_Butler_Admin`) → Click **Clone**:
   * **Label:** `PDF Butler Admin Local`
   * **API Name:** `PDF_Butler_Admin_Local`
2. Open **`PDF_Butler_Admin_Local`** → **Assigned Connected Apps → Edit** → Add your regional Connected App (e.g., **`PDF_Butler_EU1`**) and save.
3. Click **Manage Assignments → Add Assignment** → Assign `PDF_Butler_Admin_Local` to your Admin user.
4. **Setup → Apps → Packaging → Installed Packages** → Next to **PDF Butler**, click **Manage Licenses** and assign a license to your user.

### 3.3 Registration & OAuth
1. Open **App Launcher → PDF Butler → PDF Butler Admin** tab.
2. Select your region (e.g., `EU1`) and complete registration/subscription. Save the welcome email credentials safely—you need the same credentials for SIGN Butler.

---

## 4. Step 2: Installing & Configuring SIGN Butler V2

### 4.1 AppExchange Installation
1. On AppExchange, search for **Digital Signatures by PDF Butler** (**SIGN Butler** / `cadmus_sign2`) and install using **Install for Admins Only**.
2. Approve third-party website access and verify both packages appear under **Setup → Installed Packages**:
   * **PDF Butler** (`cadmus_core`)
   * **SIGN Butler** (`cadmus_sign2`)

### 4.2 Permission Set, Actionable Record Type & License
1. **Setup → Users → Permission Sets** → Locate **`SIGN Butler Admin`** (`cadmus_sign2__SIGN_Butler_Admin`) → Click **Clone**:
   * **Label:** `SIGN Butler Admin Local`
   * **API Name:** `SIGN_Butler_Admin_Local`
2. Open **`SIGN_Butler_Admin_Local`** → **Object Settings → Actionables (`cadmus_core__Actionable__c`)** → Click **Edit**:
   * Verify full CRUD + View All / Modify All object permissions.
   * Under **Record Type Assignments**, ensure **`SIGN Butler`** (`cadmus_sign2__SIGN_Butler`) is **checked/visible** and save.
3. Click **Manage Assignments** → Assign `SIGN_Butler_Admin_Local` to your Admin user.
4. **Setup → Installed Packages → SIGN Butler → Manage Licenses** → Assign a license to your user.

### 4.3 Authorize SIGN Butler
1. Open **App Launcher → SIGN Butler → Admin** tab.
2. Enter your **PDF Butler Username** and **PDF Butler Admin Password**, then click **Check credentials**.
3. When the Salesforce OAuth prompt appears for **`SIGN Butler Connected`**, click **Allow**.

---

## 5. Step 3: Word Template Design & `SIGN_PLACEHOLDER` Setup

### 5.1 Word Template Merge Syntax
PDF Butler `.docx` templates use **`[[!TAG_NAME!]]`** merge syntax (not `{!...}` Salesforce formula syntax).

Create a `.docx` file (e.g., `docs/Test_NDA_Agreement.docx`):

```text
NON-DISCLOSURE & SERVICE AGREEMENT

This Agreement is made on [[!TODAY_DATE!]] between:
Company: [[!ACCOUNT_NAME!]]
Representative: [[!CONTACT_NAME!]] ([[!CONTACT_EMAIL!]])
Deal Value: [[!OPP_AMOUNT!]]

Terms & Conditions:
1. Confidentiality obligations shall remain in force for 2 years.
2. Services will commence upon execution of this document.

IN WITNESS WHEREOF, the parties hereto have executed this Agreement.

Client Signature:

[[!SIGN_PLACEHOLDER_1!]]

Name: [[!CONTACT_NAME!]]
Date: [[!TODAY_DATE!]]
```

### 5.2 Signature Placeholders in SIGN Butler V2 (`SIGN_PLACEHOLDER` ConfigType)

> [!IMPORTANT]
> In **SIGN Butler V2 (`cadmus_sign2`)**, do **NOT** leave raw unmapped `#SIG01_100_200#` text in your Word file. If SIGN Butler V2 finds no mapped `SIGN_PLACEHOLDER`, it fails with:
> **`Number of stakeholder not equal to number of sign places. No. of sign places are 0 and No. of stakeholders are 1`**

Instead:
1. Put **`[[!SIGN_PLACEHOLDER_1!]]`** in your `.docx` file (and `[[!SIGN_PLACEHOLDER_2!]]` for a second signer, etc.).
2. Map **`[[!SIGN_PLACEHOLDER_1!]]`** inside **Open PDF Butler → Config Types** using Type = **`SIGN_PLACEHOLDER`** (detailed in Section 6.2).
   * PDF Butler automatically assigns sequence number `1` to the first top-level `SIGN_PLACEHOLDER`, matching Stakeholder `Signature order = 1`.
   * You can pick a display scale (`100%`, `75%`, `50%`, or `25%`).

### 5.3 Critical `.docx` Rules (Avoid Upload Failures & Broken Tags)
1. **Must be a genuine OpenXML `.docx` archive:** Do not rename a plain `.txt` file to `.docx`—author it in Microsoft Word or Google Docs (*Download as `.docx`*).
2. **Disable Font Embedding in MS Word (Prevents 10+ MB File Size Errors):**
   * MS Word's *"Embed fonts in the file"* option embeds `.odttf` font files (~11–20 MB) inside the `.docx`, which triggers **`The document is too big for your license type`**.
   * **Fix in Word:** **File → Options → Save → Uncheck `"Embed fonts in the file"`** → Save (your template should be ~7–30 KB).
   * *(Google Docs `.docx` exports strip embedded fonts automatically.)*
3. **Never split a tag across formatting runs:** Type each `[[!...]]` tag in one clean pass without bolding/recoloring only part of the tag. Select the *entire* tag if styling it.

---

## 6. Step 4: End-to-End Integration Configuration

### 6.0 Sample CRM Data & Why `OpportunityContactRole` Is Used
Create test records in Salesforce:
1. **Account:** e.g., `Acme Test Corp`
2. **Contact** (under the Account): e.g., `Acme Summo` with a valid **Email** you can access.
3. **Opportunity** (under the Account): e.g., `Acme NDA Test Deal`, **Amount** = `10000`.
4. **Opportunity Contact Role:** Add your Contact and mark **Primary (`IsPrimary = true`)**.

**Why `OpportunityContactRole` instead of Account + Contact?**
* An `Opportunity` has a lookup to `Account`, **not** directly to `Contact`. An Account can have dozens of Contacts (IT, Finance, Legal, Execs).
* `OpportunityContactRole` is Salesforce's standard junction linking specific Contacts to a specific Opportunity with **`Role`** (e.g., *Decision Maker*) and **`IsPrimary`**, guaranteeing your SOQL query returns **1 deterministic signer** per deal.
* **How to set `IsPrimary = true` in Lightning Experience:** Open the Opportunity → **Contact Roles** related list → click the **dropdown arrow (`▼`)** at the top-right of the Contact Roles card → **Edit Contact Roles** → select the **Primary** radio button next to your Contact → **Save**.

---

### 6.1 Create Data Sources (`cadmus_core__Data_Source__c`)
Open **App Launcher → PDF Butler → Data Sources → New** and create **2 Data Sources** (Record Type: **`SOQL`**):

1. **`DS_Opportunity_Details`**
   ```sql
   SELECT Id, Name, Amount, Account.Name
   FROM Opportunity
   WHERE Id = :recordId
   ```
2. **`DS_Signer_PrimaryContact`**
   ```sql
   SELECT Id, ContactId, Contact.FirstName, Contact.LastName, Contact.Name, Contact.Email
   FROM OpportunityContactRole
   WHERE OpportunityId = :recordId AND IsPrimary = true
   LIMIT 1
   ```

---

### 6.2 Create & Configure Doc Config (Including `Delivery option` & Dynamic `Document Title`)

1. Open **App Launcher → PDF Butler → Doc Configs → New**.
2. Select Record Type: **`Main Word Document`** (`MAIN`).
3. Configure key fields:
   * **Doc Config Name:** `NDA Agreement`
   * **Document Title (`cadmus_core__Document_Title__c`):** Controls the output filename (PDF Butler adds `.pdf` automatically). Use dynamic tags:
     ```text
     NDA - [[!ACC_NAME!]] - [[!OPP_NAME!]]
     ```
     *(If left blank, PDF Butler falls back to `<CustomerDocumentConfigId>_<timestamp>.pdf`.)*
   * **Delivery option (`cadmus_core__Delivery_option__c`):** Controls **where/how the generated file is saved**, *not* the `.pdf` format (Word-to-PDF conversion comes from `Main Word Document`):
     * **`FILES`** / **`FILES_OVERWRITE`** / **`FILES_ADD_VERSION`**: Saves the generated PDF to **Salesforce Files** on the record. (Use **`FILES`** when testing or archiving drafts.)
     * **`BASE64`**: Returns the PDF in memory **without saving an unsigned copy** to Files (useful when you only want SIGN Butler to save the final signed PDF).
     * **`ATTACHMENTS`**: Legacy Classic Notes & Attachments (avoid in Lightning).
4. Click **Save**, then click **Open PDF Butler** (top-right button):
   * Link both Data Sources: **`DS_Opportunity_Details`** and **`DS_Signer_PrimaryContact`**.
   * Upload your lightweight `.docx` template (`Test_NDA_Agreement.docx`).
   * Map **Config Types**:
     * `[[!ACCOUNT_NAME!]]` $\rightarrow$ Single Value from `DS_Opportunity_Details` (`Account.Name`)
     * `[[!OPP_AMOUNT!]]` $\rightarrow$ Single Value from `DS_Opportunity_Details` (`Amount`)
     * `[[!CONTACT_NAME!]]` $\rightarrow$ Single Value from `DS_Signer_PrimaryContact` (`Contact.Name`)
     * `[[!CONTACT_EMAIL!]]` $\rightarrow$ Single Value from `DS_Signer_PrimaryContact` (`Contact.Email`)
     * `[[!TODAY_DATE!]]` $\rightarrow$ Today / Date ConfigType
     * `[[!ACC_NAME!]]` & `[[!OPP_NAME!]]` $\rightarrow$ **`TITLE`** ConfigTypes (for `Document Title`) mapped to `Account.Name` and `Name`
     * `[[!SIGN_PLACEHOLDER_1!]]` $\rightarrow$ **`SIGN_PLACEHOLDER`** ConfigType (e.g., `100%` scale)
   * Click **Save to Server**.

---

### 6.3 Create Custom Lookup, Sign Request Template & Stakeholder

1. **Create Opportunity Lookup on `Sign request` (`cadmus_sign2__Sign_request__c`):**
   * Out of the box, `Sign_request__c` only has an `Account__c` lookup.
   * Go to **Setup → Object Manager → Sign request → Fields & Relationships → New → Lookup Relationship** → Related To **`Opportunity`** (API Name: `Opportunity__c`), grant Field-Level Security to Admin/User profiles, and add the **Sign requests** related list to your **Opportunity Layout** (alongside **Files**).

2. **Create Sign Request Template (`cadmus_sign2__Sign_request_template__c`):**
   * Open **App Launcher → SIGN Butler → Sign request templates → New**:
     * **Sign request template Name:** `NDA_Sign_Template`
     * **Master Object / Lookup Object Name:** `Opportunity__c` *(select the Opportunity lookup field)*
     * **Master Object Field for Sign Request Name (`Lookup_field_name__c`):** `Name`
     * **Days Till Expired:** `14` *(optional)*
     * **Certificate Required:** Checked *(optional, generates signing certificate)*
     * **Email Templates:** Leave default to use built-in active English templates in `SignButlerEmails4`.

3. **Add Stakeholder (`cadmus_sign2__Stakeholder__c`):**
   * In the **Stakeholders** step/related list of `NDA_Sign_Template`, add **1 Stakeholder**:
     * **Role:** `Signer`
     * **Signature order:** `1` *(matches the first `SIGN_PLACEHOLDER`)*
     * **Datasource:** **`DS_Signer_PrimaryContact`**
     * **Id field:** `ContactId`
     * **First name field:** `Contact.FirstName`
     * **Last name field:** `Contact.LastName`
     * **Email field:** `Contact.Email`
     * **Sign method:** `Scribble;Handwritten`
   * Save the Stakeholder and Template.

---

### 6.4 Create PDF Butler Pack & SIGN Butler Actionable

1. **Create PDF Butler Pack (`cadmus_core__Pack__c`):**
   * **App Launcher → PDF Butler → PDF Butler Packs → New**:
     * **Pack Name:** `Opportunity NDA Pack`
     * **Leading Doc Config:** `NDA Agreement`
     * **Active:** Checked (`true`)
   * Save, then under **Related → Pack DocConfigs → New**, add **`NDA Agreement`** (`Order = 1`, `Merge Sequence = 1`).

2. **Create SIGN Butler Actionable (`cadmus_core__Actionable__c`):**
   * On **`Opportunity NDA Pack`** → **Related → Actionables → New**.
   * **Record Type:** Select **`SIGN Butler`** *(important: `DocuSign` may be the default—always switch to `SIGN Butler`)*.
   * Configure fields:
     * **Actionable Name:** `Send_NDA_For_Signature`
     * **Active:** Checked (`true`)
     * **When:** **`AFTER GENERATION`** (`AFTER`)
     * **Sign Request Template:** `NDA_Sign_Template`
     * **PDF Butler Pack:** `Opportunity NDA Pack`
     * **Class:** Choose based on your UX requirement:
       * **`cadmus_sign2.Actionable_SignButlerSilent`** *(Recommended for 1-click email workflows)*: Automatically moves out of `Draft`, generates audit trails, and immediately sends the signing email in the background.
       * **`cadmus_sign2.Actionable_SignButlerNonSilent`**: Creates the Sign Request in **`Draft`** status and expects the user to open/review the Sign Request page before sending.
       * **`cadmus_sign2.Actionable_SignButlerSignNow`**: Immediately opens the signing canvas for in-person signing.

---

## 7. Step 5: Lightning Record Page Setup, Testing & Production Email Delivery

### 7.1 Wiring `LC_PreviewComponent` on Opportunity (`BASE64` vs `VIEW_THEN_SAVE` vs `FILES`)
1. Open an **Opportunity → Gear Icon → Edit Page** (Lightning App Builder).
2. Add a tab (e.g., `Butler Preview`) and drag **`cadmus_core:LC_PreviewComponent`** onto it.
3. Configure properties:
   * **`docConfigId`**: Paste **`Customer Document Config Id`** (`cadmus_core__CustomerDocumentConfigId__c` UUID from `NDA Agreement`).
     * *Why this works dynamically for every Opportunity:* Leaving **`recordId`** blank tells Lightning to pass whichever Opportunity record the user is currently viewing into `:recordId` in your SOQL Data Sources. Using the External UUID also keeps the configuration portable across Sandboxes/Prod.
   * **`packDocConfigs`**: Paste **`Customer Pack Id`** (`cadmus_core__Customer_Pack_Id__c`, e.g., `00DgK00000h7y3V_a07gK00001BEbXx`) so clicking the action button runs **`Opportunity NDA Pack`** and fires **`Send_NDA_For_Signature`**.
   * **`buttonActionText`**: e.g., `Send for Signature`
   * **`deliveryTypeOverwrite`**:
     * **`VIEW_THEN_SAVE`** *(Recommended)*: Previewing renders the PDF **without saving** it to Files; clicking the Pack button saves the PDF (per `Doc Config`'s `FILES` setting) and triggers SIGN Butler.
     * **`BASE64`**: Pure preview only (never saves via the previewer).
     * **`NONE`**: Uses `Doc Config`'s `Delivery option` immediately on preview.
   * **`showPreviewToolbar`**: `true` *(optional, shows browser PDF toolbar)*
   * *Note on Downloads:* Clicking the browser PDF viewer's built-in `⬇` download icon only saves locally on the user's PC. To simultaneously **download + save to Salesforce Files** in one click, pair a **`cadmus_core:LC_ConvertComponent`** button with `deliveryTypeOverwrite = NONE` (`FILES`) and `doDownload = true`.

---

### 7.2 Improving the Sign Request Record Page
The managed **`cadmus_sign2__Sign_request_Record_Page`** places **`cadmus_sign2:signRequestV1`** in the header and leaves the `Main` and `Sidebar` regions empty. For easier admin/user visibility:
* **Setup → Lightning App Builder → `Sign request Record Page` → Clone** → Drag **Record Detail** and **Related Lists** (Audit Trails, Files) into the `Main` / `Sidebar` regions, then **Activate as Org Default**.

---

### 7.3 Sending Reliably to Customer `@gmail.com` Inboxes (SPF, DKIM, DMARC & OWA)
Customers with **`@gmail.com`** email addresses receive SIGN Butler emails reliably **as long as the Sender (`FromAddress`) is NOT an unauthenticated `@gmail.com` address**.

> [!WARNING]
> **Avoid `@gmail.com` $\rightarrow$ `@gmail.com` from Salesforce servers:**
> If your Salesforce User's Email is `@gmail.com` and no Org-Wide Email Address is set, Salesforce sends the email claiming `From: user@gmail.com` from Salesforce's mail relay. Google's DMARC/anti-spoofing policy frequently **bounces** (`EmailMessage.IsBounced = true`) self-spoofed `@gmail.com` messages containing one-time signing links.
> * Also note: Salesforce's user-level *Send through Gmail* only applies to manual UI emails—not background Apex (`Messaging.sendEmail`) used by SIGN Butler.

**Production Best Practice (for sending directly to `@gmail.com` customers):**
1. **Verified Company Domain Org-Wide Email Address (OWA):**
   * **Setup → Email → Organization-Wide Addresses → Add** (e.g., `contracts@yourcompany.com`), verify it, and allow the required profiles.
2. **Full Email Authentication (SPF + DKIM + DMARC):**
   * **Setup → Email → DKIM Keys**: Create a DKIM key for `yourcompany.com`, publish the 2 DNS `CNAME` records, and activate.
   * Add `include:_spf.salesforce.com` to your domain's **SPF** DNS record and publish a **DMARC** record (`_dmarc.yourcompany.com`).
3. **Lock the OWA on your Sign Request Template:**
   * On `NDA_Sign_Template`, enable **`Static OWA`** (`cadmus_sign2__Static_OWA__c = true`) and populate **`OWA Id`** (`cadmus_sign2__OWA_Id__c`) and **`OWA for Warn/Expire/Reminder Batch`**.
   * *(Optional)* Populate **`Reply To Data Source` / `Reply To Field`** with the Opportunity Owner's email so customer replies still go to the Sales Rep.
4. *(Alternative if your org uses Google Workspace or custom consumer Gmail sending)*: Configure **Salesforce Email Relay $\rightarrow$ `smtp-relay.gmail.com:587`** (for Google Workspace) or implement SIGN Butler's global **`cadmus_sign2.IEmailSender`** interface in **`Email_Sender_Overwrite_Class__c`** backed by a Gmail API Named Credential.

---

## 8. End-to-End Testing Guide (Step-by-Step for Any New Tester)

Follow this step-by-step test script from scratch to validate the entire PDF Butler + SIGN Butler V2 pipeline—from creating CRM records to verifying the signed PDF in Salesforce Files.

### 8.1 Step 1: Create a Test Account
1. In Salesforce, open the **Accounts** tab and click **New**.
2. Enter:
   * **Account Name:** e.g., `Global Tech Demo Corp`
3. Click **Save**.

### 8.2 Step 2: Create a Test Contact (Signer)
1. On your new Account, go to **Related → Contacts → New** (or **Contacts → New**).
2. Enter:
   * **First Name:** e.g., `Alex`
   * **Last Name:** e.g., `Tester`
   * **Account Name:** `Global Tech Demo Corp`
   * **Email:** Enter a **real email inbox you can open** right now.
     > [!IMPORTANT]
     > Avoid setting the Contact's email to the exact same `@gmail.com` address as your Salesforce User's Email when testing without a custom domain OWA—use a separate test inbox or ensure your User/OWA uses a verified non-Gmail domain so Gmail does not bounce self-to-self messages.
3. Click **Save**.

### 8.3 Step 3: Create a Test Opportunity
1. On `Global Tech Demo Corp`, go to **Related → Opportunities → New** (or **Opportunities → New**).
2. Enter:
   * **Opportunity Name:** e.g., `Global Tech NDA Deal`
   * **Account Name:** `Global Tech Demo Corp`
   * **Stage:** `Prospecting` (or any open stage)
   * **Close Date:** Any future date
   * **Amount:** `25000` *(tested in the `[[!OPP_AMOUNT!]]` merge field)*
3. Click **Save**.

### 8.4 Step 4: Link the Contact via Opportunity Contact Role (`IsPrimary = true`)
1. Open **`Global Tech NDA Deal`**.
2. Scroll to the **Contact Roles** related list and click **Add Contact Roles**.
3. Search and select **`Alex Tester`**, click **Next**, pick a **Role** (e.g., `Decision Maker`), and click **Save**.
4. **Mark Primary (`IsPrimary = true`):**
   * On the **Contact Roles** related list, click the **dropdown arrow (`▼`)** at the top-right of the Contact Roles card and click **Edit Contact Roles**.
   * Select the **Primary** radio button next to **`Alex Tester`** and click **Save**.

### 8.5 Step 5: Preview the PDF (Without Saving to Files)
1. Stay on **`Global Tech NDA Deal`** and click the **`Butler Preview`** tab (`LC_PreviewComponent`).
2. Confirm the preview loads cleanly and inspect the document content:
   * Current date appears on the agreement date lines (`[[!TODAY_DATE!]]`).
   * **Company** displays `Global Tech Demo Corp` (`[[!ACCOUNT_NAME!]]`).
   * **Representative** displays `Alex Tester` and their email (`[[!CONTACT_NAME!]]`, `[[!CONTACT_EMAIL!]]`).
   * **Deal Value** displays `25000` (`[[!OPP_AMOUNT!]]`).
   * The signature placeholder area appears cleanly below `Client Signature:`.
3. Check the Opportunity's **Files** related list:
   * If `deliveryTypeOverwrite = VIEW_THEN_SAVE` (or `BASE64`), confirm **no file was saved yet** just from previewing.

### 8.6 Step 6: Trigger the Pack & Send for Signature
1. Click the Pack action button inside the **`Butler Preview`** component (e.g., **`Send for Signature`**).
2. Wait a few seconds for PDF Butler + `Actionable_SignButlerSilent` to finish, then refresh the Opportunity page.
3. Check the **Related** tab on `Global Tech NDA Deal`:
   * **Files:** Confirm `NDA - Global Tech Demo Corp - Global Tech NDA Deal.pdf` (dynamic `Document Title`) is now saved.
   * **Sign requests:** Open the newly created **`Global Tech NDA Deal`** Sign Request record and verify:
     * **Status:** `Sent` (not `Draft`)
     * **Error Message:** *(blank)*
     * **Signed / Total Nr of Signers:** `0/1`
     * **Audit Trails:** `CREATE_SIGN_REQUEST` and `NOTIFICATION_SIGN_SEND` records exist.

### 8.7 Step 7: Complete Signing as the Customer
1. Open **`Alex Tester`**'s email inbox (check Inbox and Spam/Updates just in case).
2. Open the email titled **"Please sign your document with name Global Tech NDA Deal"** and click **SIGN DOCUMENT**.
3. In the SIGN Butler browser portal:
   * Review the merged NDA document.
   * Accept the consent prompt if shown.
   * Click the signature box (`SIGN_PLACEHOLDER`), draw or type your signature, and click **Sign / Submit**.
4. Confirm you see the signing completion confirmation screen (and receive the **"The document with name Global Tech NDA Deal is signed"** email with the **DOWNLOAD DOCUMENT** button).

### 8.8 Step 8: Verify Final Completion in Salesforce
1. Return to Opportunity **`Global Tech NDA Deal`** in Salesforce and refresh.
2. **Verify `Files` Related List:**
   * Confirm **`NDA - Global Tech Demo Corp - Global Tech NDA Deal_signed.pdf`** is automatically attached!
   * Open it and confirm the handwritten/scribbled signature is embedded cleanly at the signature line.
3. **Verify `Sign requests` Related List:**
   * Open the Sign Request record and confirm:
     * **Status:** **`Finished`**
     * **Signed / Total Nr of Signers:** **`1/1`**
     * **End Status Reached On:** populated with the completion timestamp
   * **Verify Audit Trails (`Audit_Trail__c`):** Confirm the full sequence is logged (`CREATE_SIGN_REQUEST` $\rightarrow$ `NOTIFICATION_SIGN_SEND` $\rightarrow$ `EMAIL_SIGN` $\rightarrow$ `SIGNER_EMAIL_CONSENT` $\rightarrow$ `SIGNER_EMAIL_SIGNED` $\rightarrow$ `DONE_FINISHED` $\rightarrow$ `NOTIFICATION_FINISHED_SEND`).

---

## 9. Troubleshooting & Real-World Gotchas

| Symptom / Error | Root Cause | Verified Solution |
| :--- | :--- | :--- |
| **`Number of stakeholder not equal to number of sign places. No. of sign places are 0 and No. of stakeholders are 1`** | Raw `#SIG01_100_200#` text was placed in `.docx` without a `SIGN_PLACEHOLDER` ConfigType. | Put `[[!SIGN_PLACEHOLDER_1!]]` in `.docx`, re-upload in **Open PDF Butler**, and add a **`SIGN_PLACEHOLDER`** ConfigType. Click **Save to Server**. |
| **`The document is too big for your license type. Check if there are picture that are too big.`** | MS Word embedded `.odttf` fonts inside the `.docx` (inflating a 7 KB template to ~11.7 MB). | In MS Word: **File → Options → Save → uncheck `"Embed fonts in the file"`** and re-save (or export `.docx` via Google Docs). |
| **`Open PDF Butler` does not open / redirects / shows blank** | Pop-up blocker, blocked 3rd-party cookies, stale session, or missing Trusted URLs. | Allow pop-ups & 3rd-party cookies for `pdfbutler.com` and `force.com`; add `eu1.pdfbutler.com` & `signv2eu1.pdfbutler.com` to **Trusted URLs** and Lightning URL to **Trusted Domains for Inline Frames**. |
| **`Sign_request__c` stays in `Draft` and no email sends** | Actionable uses `Actionable_SignButlerNonSilent` (which creates a `Draft`). | Switch Actionable `Class__c` to **`cadmus_sign2.Actionable_SignButlerSilent`**. |
| **`EmailMessage.IsBounced = true` for `Please sign...` email** | Sending `From: @gmail.com` $\rightarrow$ `To: @gmail.com` via Salesforce servers fails Gmail DMARC. | Use a verified **company domain OWA + DKIM/SPF/DMARC** (or non-Gmail sender email in Dev / Google Workspace SMTP Relay / `cadmus_sign2.IEmailSender` + Gmail API). |
| **Previewing saves duplicate PDFs into Opportunity Files** | `LC_PreviewComponent` has `deliveryTypeOverwrite = NONE` while `Doc Config` uses `FILES`. | Set `deliveryTypeOverwrite` to **`VIEW_THEN_SAVE`** (with `packDocConfigs`) or **`BASE64`** (preview-only). |
| **Generated filenames show UUID + timestamp** | `Document Title` is blank or missing `TITLE` ConfigTypes. | Set `Document Title` on `Doc Config` using `[[!...]]` tags and map matching **`TITLE`** ConfigTypes in PDF Butler Builder. |

---

## 10. Verified Reference Configuration (`Butler_Dev`)

The following end-to-end configuration was implemented and verified in `Butler_Dev` (`00DgK00000h7y3VUAQ`), completing full lifecycle execution (`CREATE_SIGN_REQUEST` $\rightarrow$ `SIGNER_EMAIL_SIGNED` (`HAND_WRITTEN`) $\rightarrow$ `Finished`, with `NDA - Acme Test Corp - Acme NDA Test Deal_signed.pdf` saved back to Opportunity **Files**):

* **Packages:** `PDF Butler - Winter 26 v1.4` (`cadmus_core` `1.540.0.1`) & `SIGN Butler V2 - Summer 26 - v1.5` (`cadmus_sign2` `1.315.0.1`)
* **Permission Sets:** `PDF_Butler_Admin_Local` (with `PDF_Butler_EU1` Connected App) & `SIGN_Butler_Admin_Local` (with `SIGN_Butler` Actionable Record Type)
* **Data Sources:** `DS_Opportunity_Details` (`00DgK00000h7y3V_a03gK00001Gg62T`) & `DS_Signer_PrimaryContact` (`00DgK00000h7y3V_a03gK00001Gfzyj`)
* **Doc Config:** `NDA Agreement` (`f83cb9f0-a45f-49e1-98ef-d68f488df439`, `Main Word Document`, `FILES`, Title: `NDA - [[!ACC_NAME!]] - [[!OPP_NAME!]]`)
* **Sign Request Template & Stakeholder:** `NDA_Sign_Template` (`Lookup_object_name__c = Opportunity__c`, `Lookup_field_name__c = Name`) + Signer Order `1` (`ContactId`, `Contact.FirstName`, `Contact.LastName`, `Contact.Email`, `Scribble;Handwritten`)
* **Pack & Actionable:** `Opportunity NDA Pack` (`00DgK00000h7y3V_a07gK00001BEbXx`) + `Send_NDA_For_Signature` (`SIGN Butler` RT, `AFTER`, `cadmus_sign2.Actionable_SignButlerSilent`)
* **Opportunity Page (`Opportunity_Record_Page`):** `cadmus_core:LC_PreviewComponent` (`deliveryTypeOverwrite = VIEW_THEN_SAVE`, `docConfigId = f83cb9f0-a45f-49e1-98ef-d68f488df439`, `packDocConfigs = 00DgK00000h7y3V_a07gK00001BEbXx`)

---

## 11. Shareable Implementation Checklist

- [ ] **1. Org Preparation**
  - [ ] Set Email Deliverability to `All email`.
  - [ ] Verify the sender/admin Salesforce User email address.
  - [ ] Enable Folders and Enhanced Sharing for Lightning Email Templates.
  - [ ] Add regional PDF Butler & SIGN Butler URLs to **Trusted URLs** and Lightning domain to **Trusted Domains for Inline Frames**.
- [ ] **2. Install & Configure PDF Butler**
  - [ ] Install **PDF Butler** (*Install for Admins Only*).
  - [ ] Clone `PDF Butler Admin` $\rightarrow$ `PDF_Butler_Admin_Local`, assign regional Connected App (`PDF_Butler_EU1`), and assign to Admin.
  - [ ] Assign Managed Package License and complete registration on **PDF Butler Admin** tab.
- [ ] **3. Install & Configure SIGN Butler V2**
  - [ ] Install **SIGN Butler** (*Install for Admins Only*).
  - [ ] Clone `SIGN Butler Admin` $\rightarrow$ `SIGN_Butler_Admin_Local`, enable `SIGN Butler` Record Type on `Actionables`, and assign to Admin.
  - [ ] Assign Managed Package License and authorize credentials (`SIGN Butler Connected`) on **SIGN Butler Admin** tab.
- [ ] **4. Template & Integration Build**
  - [ ] Author `.docx` with `[[!...]]` merge tags and `[[!SIGN_PLACEHOLDER_1!]]` (with **Embed fonts** disabled).
  - [ ] Create SOQL Data Sources (`DS_Opportunity_Details`, `DS_Signer_PrimaryContact`).
  - [ ] Create `Main Word Document` Doc Config, set `Delivery option` & `Document Title`, upload `.docx`, map `TITLE` + `SIGN_PLACEHOLDER` Config Types, and click **Save to Server**.
  - [ ] Add `Opportunity__c` lookup on `Sign_request__c` and add **Sign requests** + **Files** related lists to Opportunity Layout.
  - [ ] Create `Sign_request_template__c` + `Stakeholder__c` (`Order = 1`, `Role = Signer`).
  - [ ] Create `Pack__c` + `Pack_DocConfig__c` + `Actionable__c` (`SIGN Butler` RT, `AFTER`, `cadmus_sign2.Actionable_SignButlerSilent`).
- [ ] **5. UI Wiring, Email Auth & Verification**
  - [ ] Add `LC_PreviewComponent` (`deliveryTypeOverwrite = VIEW_THEN_SAVE`, `docConfigId`, `packDocConfigs`) to Opportunity Record Page.
  - [ ] For production `@gmail.com` customer delivery: configure verified company-domain **OWA + DKIM + SPF + DMARC** and set `Static OWA` on the Sign Request Template.
  - [ ] Run end-to-end test: preview PDF, run Pack, verify `Sign_request__c` reaches `Finished`, confirm `Audit_Trail__c` records, and confirm `*_signed.pdf` attaches to Opportunity **Files**.
