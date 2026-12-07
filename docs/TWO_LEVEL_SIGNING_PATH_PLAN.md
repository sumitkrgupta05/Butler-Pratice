# Two-Level Sequential Signing + Custom Salesforce Path Implementation Plan

This plan defines a real-world **end-to-end 2-level signing workflow** driven by a **Salesforce Custom Sales Path**, **Role Hierarchy–based internal signer resolution**, **PDF Butler (`cadmus_core`)**, **SIGN Butler V2 (`cadmus_sign2`)**, and your verified **`GmailBridgeEmailSender`**.

It is designed so you can **verify the business logic first** and then **build everything manually step-by-step** in `Butler_Dev` without disturbing your working 1-signer `NDA Agreement` setup.

---

## 1. End-to-End Scenario & Path Flow

```mermaid
flowchart LR
    S1["Stage 1: Prospecting<br/>(Account + Opp + Primary Contact)"] --> S2["Stage 2: Data & Prep<br/>(Fill Required Fields + Resolve Role Hierarchy Signer)"]
    S2 -->|"Click Quick Action:<br/>'Complete Data Prep' (Flow)"| S3["Stage 3: Internal Signing<br/>(Rep clicks 'Send for Signature' -> 0/2 Signers)"]
    S3 -->|"Order 1: Internal User Signs<br/>(Flow detects Signed__c = 1)"| S4["Stage 4: Customer Signing<br/>(Auto-emails Customer -> 1/2 Signers)"]
    S4 -->|"Order 2: Customer Signs<br/>(Flow detects Status__c = Finished)"| S5["Stage 5: Contract Executed (Closed Won)<br/>(*_signed.pdf with BOTH signatures saved)"]
```

### Stage-by-Stage Behavior & Exit Rules
| Path Step | `Opportunity.StageName` | Who Acts | Required Data / Exit Trigger |
| :--- | :--- | :--- | :--- |
| **1. Prospect** | `Prospecting` | Sales Rep (`Eastern Sales Team`) | Create Opportunity under Account, add Customer Contact to **Contact Roles** (`IsPrimary = true`). |
| **2. Data Filing** | `Data & Prep` | Sales Rep | Fill required contract fields (`Amount`, `CloseDate`, `Agreement_Start_Date__c`, `Agreement_Term_Months__c`). Click **`Complete Data Prep`** Quick Action button → validates fields + Primary Contact Role, resolves **`Internal_Signer__c`** from Role Hierarchy, stamps `Data_Prep_Completed__c = true`, and moves Path to **`Internal Signing`**. |
| **3. Internal Sign** | `Internal Signing` | Sales Rep triggers → **Internal Manager** (`Director, Direct Sales`) signs | Rep clicks **`Send for Signature`** (`Opportunity Mutual NDA Pack`). SIGN Butler creates `Sign_request__c` (`0/2`, `Pending`) and emails **ONLY Stakeholder 1** (`Order = 1`). When Internal Manager signs (`Signed__c = 1`), SIGN Butler emails Stakeholder 2 **and** a Record-Triggered Flow moves Opportunity to **`Customer Signing`**. |
| **4. Customer Sign** | `Customer Signing` | **Customer Contact** (`IsPrimary = true`) | Customer opens email, sees Internal Manager's signature already on the document, and signs block #2 (`2/2`, `Status__c = Finished`). |
| **5. Complete** | `Contract Executed` *(Type: Closed/Won)* | Automated (Flow + SIGN Butler) | Record-Triggered Flow updates Opportunity to `Contract Executed` (Path triggers completion confetti), and `*_signed.pdf` with **both signatures** is saved to Opportunity **Files**. |

---

## 2. Current `Butler_Dev` Baseline (Verified)

* **Available Role Hierarchy (`UserRole`):** `Butler_Dev` already contains an 18-role tree including:
  * `CEO` $\rightarrow$ `SVP, Sales & Marketing` $\rightarrow$ `VP, North American Sales` $\rightarrow$ **`Director, Direct Sales`** (`00EgK00000BLrKmUAL`) $\rightarrow$ **`Eastern Sales Team`** (`00EgK00000BLrKwUAL`)
* **User Licenses:** `Salesforce` license has `4` total / `2` used (`2` spare full licenses available).
* **Reusable Components:**
  * `DS_Opportunity_Details` (`a03gK00001Gg62TQAR`)
  * `DS_Signer_PrimaryContact` (`a03gK00001GfzyjQAB`)
  * `Sign_request__c.Opportunity__c` lookup field
  * `GmailBridgeEmailSender` (resolves `User` `005...`, `Contact` `003...`, and `Lead` `00Q...` emails via `targetObjectId` and routes through Google Apps Script)

---

## 3. Manual Step-by-Step Build Plan

### Phase A: Users & Role Hierarchy Setup
1. **Assign Role to Sales Rep (`Sumit Gupta`):**
   * **Setup → Users → Users → Sumit Gupta** → **Edit**:
   * **Role:** `Eastern Sales Team`
   * **Email:** keep `skgsummo5@gmail.com` (or use `skgsummo5+rep@gmail.com` if you want to distinguish rep vs manager mail in Gmail)
2. **Create Internal Signer User (Parent Role in Hierarchy):**
   * **Setup → Users → Users → New User**:
   * **First / Last Name:** e.g., `Alex` `Director`
   * **User License:** `Salesforce`
   * **Profile:** `Standard User` *(or `System Administrator` for easier multi-user testing)*
   * **Role:** **`Director, Direct Sales`** *(direct parent of `Eastern Sales Team`)*
   * **Email:** a personal Gmail inbox you can open (e.g., a second Gmail, or `skgsummo5+director@gmail.com` — Gmail delivers `+tag` addresses straight to `skgsummo5@gmail.com` while Salesforce treats it as a unique user email).
   * **Manager (on Sumit Gupta):** optionally set to `Alex Director`.
3. **Assign Licenses & Permission Sets (Optional if logging in as `Alex Director`):**
   * **Setup → Installed Packages → Manage Licenses**: assign PDF Butler & SIGN Butler licenses to `Alex Director` if they will log into Salesforce (note: signing via email link works even without logging into Salesforce).
   * Ensure Sharing Settings (**Setup → Sharing Settings**) allow `Director, Direct Sales` to view `Opportunity` (enabled by default via *Grant Access Using Hierarchies*) and check `cadmus_sign2__Sign_request__c` hierarchy access if `Alex Director` will inspect Sign Requests in-app.

---

### Phase B: Opportunity Fields, Dual Record Types, Sales Processes & Custom Path

Because `Butler_Dev` currently has **0** custom Opportunity Record Types (everything runs on the implicit Master type), creating **only one** Record Type (`Two_Level_Contract`) would force *every new Opportunity* onto the 2-level process.

To keep your current 1-level workflow as the default while isolating the new 2-level workflow, create **two explicit Record Types**:
* **`Standard_NDA` (`Standard Opportunity (1-Level NDA)` — Profile Default):** Uses `Standard_NDA_Process` (all existing standard Opportunity stages) and keeps your existing **1-level `Butler Preview`** process untouched.
* **`Two_Level_Contract` (`Two-Level Contract`):** Uses `Two_Level_Contract_Process` (5 custom stages), shows **`Two-Level Contract Path`**, enforces Stage 2 required data + `Complete Data Prep`, and displays the new **`Mutual NDA (2-Level)`** tab.

1. **Add Picklist Values on `Opportunity.StageName`:**
   * **Setup → Object Manager → Opportunity → Fields & Relationships → Stage**:
     * Add **`Data & Prep`** (Type: `Open`, Probability: `20%`)
     * Add **`Internal Signing`** (Type: `Open`, Probability: `60%`)
     * Add **`Customer Signing`** (Type: `Open`, Probability: `80%`)
     * Add **`Contract Executed`** (Type: `Closed/Won`, Probability: `100%`)
2. **Create Custom Fields on `Opportunity`:**
   * `Agreement_Start_Date__c` (`Date`) — Required in Step 2
   * `Agreement_Term_Months__c` (`Number(3,0)`) — Required in Step 2
   * `Internal_Signer__c` (`Lookup(User)`) — Populated dynamically from the Role Hierarchy (`Owner.UserRole.ParentRoleId`)
   * `Data_Prep_Completed__c` (`Checkbox`, default `false`) — Stamped `true` only by the **`Complete Data Prep`** button
3. **Create Two Sales Processes & Two Record Types:**
   * **Sales Process 1 — `Standard_NDA_Process`:** Select all 10 existing standard Opportunity stages (`Prospecting` through `Closed Won` / `Closed Lost`).
   * **Sales Process 2 — `Two_Level_Contract_Process`:** Select **only** the 5 custom Path stages (`Prospecting`, `Data & Prep`, `Internal Signing`, `Customer Signing`, `Contract Executed` — plus `Closed Lost` if desired).
   * **Record Type 1 (Profile Default) — `Standard_NDA` (`Standard Opportunity (1-Level NDA)`):** Linked to `Standard_NDA_Process`, Active = checked, set as **Default** on Profiles.
   * **Record Type 2 — `Two_Level_Contract` (`Two-Level Contract`):** Linked to `Two_Level_Contract_Process`, Active = checked, assigned to Profiles (not default).
4. **Create Path (`Setup → Path Settings`):**
   * Enable Path if not already active → **New Path**:
     * **Name:** `Two-Level Contract Path`
     * **Object:** `Opportunity`, **Record Type:** `Two-Level Contract`, **Picklist:** `Stage`
   * Configure **Key Fields** & **Guidance for Success** per step:
     * **`Prospecting`:** Key Fields = `AccountId`, `CloseDate`; Guidance = *"Add the Customer Contact under Contact Roles and mark them Primary before advancing."*
     * **`Data & Prep`:** Key Fields = `Amount`, `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, `Internal_Signer__c`; Guidance = *"Fill all agreement details, then click the **Complete Data Prep** button to lock prep data and assign the Role Hierarchy signer."*
     * **`Internal Signing`:** Key Fields = `Internal_Signer__c`, `Amount`; Guidance = *"Open the Mutual NDA tab and click **Send for Signature**. Wait for the Internal Manager (`Order 1`) to sign."*
     * **`Customer Signing`:** Key Fields = `Internal_Signer__c`, `Amount`; Guidance = *"Internal signature complete! Customer (`Order 2`) has automatically received the signing email."*
     * **`Contract Executed`:** Key Fields = `CloseDate`, `Amount`; **Enable Celebrations** (`Always` or `Often`).
5. **Add Stage Gate Validation Rules on `Opportunity` (Recommended):**
   * **`Require_Data_Prep_Button`:** Blocks manually moving to `Internal Signing` (on `Two_Level_Contract` Record Type) unless `Data_Prep_Completed__c = true`, `Amount != null`, `Agreement_Start_Date__c != null`, `Agreement_Term_Months__c != null`, and `Internal_Signer__c != null`:
     ```text
     AND(
       RecordType.DeveloperName = "Two_Level_Contract",
       TEXT(StageName) = "Internal Signing",
       OR(
         NOT(Data_Prep_Completed__c),
         ISBLANK(Amount),
         ISBLANK(Agreement_Start_Date__c),
         ISBLANK(Agreement_Term_Months__c),
         ISBLANK(Internal_Signer__c)
       )
     )
     ```
   * *(Optional guard for Steps 3→4→5)*: Also block manually clicking **`Mark Stage as Complete`** into `Customer Signing` / `Contract Executed` by having the Sign Request Flow set a hidden `System_Stage_Sync__c` timestamp or field—so only actual SIGN Butler events advance Steps 3 and 4.

---

### Phase C: "Complete Data Prep" Quick Action Flow (Resolves Role Hierarchy Signer)
Create an **Autolaunched / Screen Flow** (`Opp_Complete_Data_Prep`) exposed as a Quick Action button **`Complete Data Prep`** on the Opportunity layout:

1. **Input variable:** `recordId` (`Text`, Available for input).
2. **Get Opportunity:** `Opportunity` where `Id = recordId`.
3. **Validate Required Data + Primary Contact Role:**
   * **Get Records:** `OpportunityContactRole` where `OpportunityId = recordId` AND `IsPrimary = true` (first record).
   * **Decision (`Has Missing Prep Data?`):** Check `Amount`, `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, and `Get Primary Contact Role != null` (with `Contact.Email != null`).
   * If missing → show a clean Screen message telling the rep exactly which field or Primary Contact Role is missing, and stop.
4. **Resolve Internal Signer from Role Hierarchy:**
   * **Get Opportunity Owner (`User`):** where `Id = Get_Opportunity.OwnerId` (also fetch `UserRoleId`).
   * **Get Owner's Role (`UserRole`):** where `Id = Owner.UserRoleId` (fetch `ParentRoleId`).
   * **Get Parent Role User (`User`):** where `UserRoleId = Owner_Role.ParentRoleId` AND `IsActive = true` (first record).
     * *(Fallback if `ParentRoleId` is blank or no user found in parent role)*: fall back to `Owner.ManagerId`.
   * If no internal signer user is found → show an informative error screen.
5. **Update Opportunity:**
   * Set `Internal_Signer__c = Resolved_User.Id`
   * Set `Data_Prep_Completed__c = true`
   * Set `StageName = 'Internal Signing'`
6. **Confirmation Screen:** *"Data prep complete. Internal Signer assigned (`{!Resolved_User.Name}`). You can now send the document for 2-level signature."*
7. **Wire Quick Action:** **Opportunity → Buttons, Links, and Actions → New Action** → Type: `Flow`, Flow: `Opp_Complete_Data_Prep`, Label: `Complete Data Prep` → Add to Opportunity Page Layout / Highlight Panel.

---

### Phase D: Two-Level PDF Butler & SIGN Butler Configuration

1. **Create New Data Source (`DS_Internal_Hierarchy_Signer`) & Extend Contact Role Query:**
   * **PDF Butler → Data Sources → New (`DS_Internal_Hierarchy_Signer`, SOQL):** Fetches **every Stage 2 required field**, Role Hierarchy signer info, and deal close details:
     ```sql
     SELECT Id, Name, Amount, CloseDate, Account.Name,
            Agreement_Start_Date__c, Agreement_Term_Months__c,
            Internal_Signer__c, Internal_Signer__r.FirstName,
            Internal_Signer__r.LastName, Internal_Signer__r.Name,
            Internal_Signer__r.Email, Internal_Signer__r.UserRole.Name
     FROM Opportunity
     WHERE Id = :recordId
     ```
   * *(Note: `DS_Signer_PrimaryContact` already fetches `ContactId, Contact.FirstName, Contact.LastName, Contact.Name, Contact.Email`; optionally add `Role` to show the customer's role in the agreement table, or leave as-is and include `Role` if desired without breaking the 1-signer config.)*
2. **Author Interactive Word Template (`docs/Test_Mutual_NDA_2Level.docx`):**
   * Authored in clean OpenXML (~10–15 KB, **zero embedded fonts**) with styled executive tables merging **every Stage 2 required field + Role Hierarchy signer + Customer signer**:
     * **Commercial Terms & Schedule Table (Stage 2 Required Data):**
       * **Client Organization:** `[[!ACCOUNT_NAME!]]`
       * **Opportunity / Deal Reference:** `[[!OPP_NAME!]]`
       * **Contract Value:** `$[[!OPP_AMOUNT!]]`
       * **Agreement Effective / Start Date:** `[[!AGREEMENT_START_DATE!]]`
       * **Agreement Term:** `[[!AGREEMENT_TERM_MONTHS!]] Months`
       * **Target Close Date:** `[[!OPP_CLOSE_DATE!]]`
       * **Prepared On:** `[[!TODAY_DATE!]]`
     * **Authorized Signatories Table (2-Party Details):**
       * **Internal Signatory (Order 1 — Role Hierarchy):** `[[!INTERNAL_NAME!]]` | Role: `[[!INTERNAL_ROLE!]]` | Email: `[[!INTERNAL_EMAIL!]]`
       * **Customer Signatory (Order 2 — Primary Contact):** `[[!CONTACT_NAME!]]` | Email: `[[!CONTACT_EMAIL!]]`
     * **Interactive Clauses & Dual Execution Signature Table:**
       * Binding confidentiality & service clauses referencing **`[[!AGREEMENT_TERM_MONTHS!]]` months** commencing **`[[!AGREEMENT_START_DATE!]]`**.
       * Side-by-side execution blocks:
         * **Company / Internal Authorized Signatory (Signs First):** `[[!SIGN_PLACEHOLDER_INTERNAL!]]` + `[[!INTERNAL_NAME!]]` (`[[!INTERNAL_ROLE!]]`)
         * **Client Authorized Signatory (Signs Second):** `[[!SIGN_PLACEHOLDER_CUSTOMER!]]` + `[[!CONTACT_NAME!]]`
     * *(Optional Interactive SIGN Butler Input Fields):* SIGN Butler V2 also supports `cadmus_sign2__Form_Fields__c` / `Form_Fields_Per_Signer__c` on `Stakeholder__c` (interactive signer-filled text/checkbox inputs inside the signing portal) if you want either party to enter a confirmation note or title during signing.
3. **Create New Doc Config (`Mutual NDA 2-Level`):**
   * Record Type: `Main Word Document`, Delivery Option: `FILES`, Document Title: `Mutual NDA - [[!ACC_NAME!]] - [[!OPP_NAME!]]`
   * Link **3 Data Sources**: `DS_Opportunity_Details`, `DS_Internal_Hierarchy_Signer`, `DS_Signer_PrimaryContact`.
   * Open **PDF Butler Builder → Config Types**:
     * Map `[[!SIGN_PLACEHOLDER_INTERNAL!]]` $\rightarrow$ **`SIGN_PLACEHOLDER`** *(created/ordered 1st)*
     * Map `[[!SIGN_PLACEHOLDER_CUSTOMER!]]` $\rightarrow$ **`SIGN_PLACEHOLDER`** *(created/ordered 2nd)*
     * Map `[[!INTERNAL_NAME!]]`, `[[!CONTACT_NAME!]]`, `[[!OPP_AMOUNT!]]`, `[[!ACC_NAME!]]`, `[[!OPP_NAME!]]` (`TITLE`), etc.
     * Click **Save to Server**.
4. **Create New Sign Request Template (`NDA_TwoLevel_Sign_Template`):**
   * **SIGN Butler → Sign request templates → New:**
     * `Lookup object name`: `Opportunity__c`
     * `Lookup field name`: `Name`
     * `Email Sender Overwrite Class`: **`GmailBridgeEmailSender`** *(required so both User & Contact emails use your Gmail Bridge)*
     * `Certificate Required`: Checked *(optional)*
5. **Add 2 Sequential Stakeholders (`Stakeholder__c`):**
   * **Stakeholder 1 (Internal User — Signs FIRST):**
     * **Role:** `Signer`
     * **Signature order:** **`1`**
     * **Datasource:** `DS_Internal_Hierarchy_Signer`
     * **Id field:** `Internal_Signer__c`
     * **First name field:** `Internal_Signer__r.FirstName`
     * **Last name field:** `Internal_Signer__r.LastName`
     * **Email field:** `Internal_Signer__r.Email`
     * **Sign method:** `Scribble;Handwritten`
   * **Stakeholder 2 (Customer — Signs SECOND):**
     * **Role:** `Signer`
     * **Signature order:** **`2`**
     * **Datasource:** `DS_Signer_PrimaryContact`
     * **Id field:** `ContactId`
     * **First name field:** `Contact.FirstName`
     * **Last name field:** `Contact.LastName`
     * **Email field:** `Contact.Email`
     * **Sign method:** `Scribble;Handwritten`
6. **Create New Pack & Actionable:**
   * **PDF Butler Pack:** `Opportunity Mutual NDA Pack` (Leading Doc Config = `Mutual NDA 2-Level`, Active = `true`, Pack DocConfig Order `1`).
   * **Actionable (`SIGN Butler` RT):** `Send_Mutual_NDA_2Level`, Active = `true`, When = **`AFTER`**, Class = **`cadmus_sign2.Actionable_SignButlerSilent`**, Sign Request Template = **`NDA_TwoLevel_Sign_Template`**.

---

### Phase E: Automated Path Progression Flow (`Sign_request__c` $\rightarrow$ `Opportunity`)
Create a **Record-Triggered Flow** (`Sign_Request_Sync_Opportunity_Path`):
* **Object:** `Sign request` (`cadmus_sign2__Sign_request__c`)
* **Trigger:** A record is updated
* **Entry Condition:** `{!$Record.Opportunity__c}` Is Null `False` **AND** `{!$Record.cadmus_sign2__Request_template__c}` equals your `NDA_TwoLevel_Sign_Template` Id *(or `Total_Nr_of_Signers__c = 2`)* **AND** (`Status__c` Is Changed **OR** `Signed__c` Is Changed)
* **Optimize for:** Actions and Related Records
* **Decision Outcomes:**
  1. **Internal Signer Finished (`1/2`):**
     * Conditions: `cadmus_sign2__Status__c = 'Pending'` **AND** `cadmus_sign2__Signed__c = 1` **AND** `cadmus_sign2__Total_Nr_of_Signers__c = 2`
     * Action: **Update Records** on `Opportunity` where `Id = {!$Record.Opportunity__c}` $\rightarrow$ set `StageName = 'Customer Signing'`.
  2. **Customer / All Signers Finished (`2/2`):**
     * Conditions: `cadmus_sign2__Status__c = 'Finished'`
     * Action: **Update Records** on `Opportunity` where `Id = {!$Record.Opportunity__c}` $\rightarrow$ set `StageName = 'Contract Executed'`.
  3. *(Optional)* **Rejected / Revoked / Expired:**
     * Conditions: `cadmus_sign2__Status__c` in (`Rejected`, `Revoked`, `Expired`, `Failed`)
     * Action: Update `Opportunity` (e.g., reset `StageName = 'Data & Prep'`, `Data_Prep_Completed__c = false`) or post Chatter alert.

---

### Phase F: Lightning Record Page Wiring (`Opportunity_Record_Page`)
1. **Setup → Lightning App Builder → Edit `Opportunity_Record_Page`:**
2. Confirm the **Path** component is placed right below the Highlights Panel (Salesforce automatically renders **`Two-Level Contract Path`** on `Two-Level Contract` records and standard stages on `Standard_NDA`).
3. Keep the existing **`Butler Preview`** tab (1-Level) visible when **`Record Type` Not Equal `Two-Level Contract`** (so both `Standard Opportunity (1-Level NDA)` and legacy Master records keep using the 1-level flow).
4. Add a second tab **`Mutual NDA (2-Level)`** containing **`cadmus_core:LC_PreviewComponent`** with Component Visibility set to **`Record Type` Equal `Two-Level Contract`**:
   * `docConfigId`: `CustomerDocumentConfigId__c` of `Mutual NDA 2-Level`
   * `packDocConfigs`: `Customer_Pack_Id__c` of `Opportunity Mutual NDA Pack`
   * `deliveryTypeOverwrite`: `VIEW_THEN_SAVE`
   * `buttonActionText`: `Send for 2-Level Signature`

---

## 4. End-to-End Verification Checklist (Manual Test Script)

1. **Stage 1 (`Prospecting`):**
   * Log in as **Sumit Gupta** (`Eastern Sales Team`).
   * Create a new Opportunity with Record Type **`Two-Level Contract`** under a test Account, leave `Amount` / `Agreement_Start_Date__c` blank initially, and add a Customer Contact (e.g., `MS Dhoni`, `skgsummodev5@gmail.com`) as **`IsPrimary = true`** Contact Role.
   * Move Path to **`Data & Prep`**.
2. **Stage 2 (`Data & Prep` $\rightarrow$ `Complete Data Prep` Button):**
   * Try clicking **`Complete Data Prep`** before filling `Agreement_Start_Date__c` → verify the Flow warns about missing required data (and Validation Rule prevents manually jumping to `Internal Signing`).
   * Fill `Amount`, `Agreement_Start_Date__c`, and `Agreement_Term_Months__c`, then click **`Complete Data Prep`**.
   * **Verify:** `Internal_Signer__c` automatically populates with **`Alex Director`** (`Director, Direct Sales` from Role Hierarchy!), `Data_Prep_Completed__c = true`, and Path advances to **`Internal Signing`**.
3. **Stage 3 (`Internal Signing` $\rightarrow$ Order 1 Signs):**
   * Open **`Mutual NDA (2-Level)`** tab and click **`Send for 2-Level Signature`**.
   * **Verify:**
     * `Sign_request__c` is created with `Status = Pending`, `Signed / Total = 0/2`.
     * **ONLY `Alex Director`'s email** receives the signing request (`skgsummodev5@gmail.com` receives **nothing** yet).
   * Open `Alex Director`'s email, click **SIGN DOCUMENT**, and sign placeholder #1.
   * **Verify:**
     * `Sign_request__c` updates to `Signed / Total = 1/2`.
     * **`Sign_Request_Sync_Opportunity_Path`** Flow automatically advances the Opportunity Path from **`Internal Signing`** $\rightarrow$ **`Customer Signing`**.
     * **Customer (`skgsummodev5@gmail.com`)** automatically receives the signing email!
4. **Stage 4 (`Customer Signing` $\rightarrow$ Order 2 Signs $\rightarrow$ Path Complete):**
   * Open `skgsummodev5@gmail.com`'s email, click **SIGN DOCUMENT**, confirm `Alex Director`'s signature is visible in block #1, and sign block #2.
   * **Verify:**
     * `Sign_request__c` moves to **`Finished`** (`2/2`) with full Audit Trails for both signers.
     * Opportunity Path automatically advances to **`Contract Executed`** (`Closed Won`) with completion celebration.
     * **`Mutual NDA - <Account> - <Opp>_signed.pdf`** containing **both signatures** is saved in Opportunity **Files**.

---

## 5. Optimal Automated Implementation Strategy (SFDX + CLI Execution Plan)

Instead of clicking through 25+ Setup screens manually, **~95% of this entire build can be automated cleanly via SFDX metadata, Salesforce CLI, Flows-as-XML, and Apex/Python**, leaving only **1 short browser step (~60 seconds)** for PDF Butler's Cloud Builder (`Open PDF Butler`).

### What Is Automated vs. What Needs the Browser

| Component | How It Will Be Built | Automation Mode |
| :--- | :--- | :--- |
| **1. Role Hierarchy & Users** | Assign `Sumit Gupta` to `Eastern Sales Team` (`00EgK00000BLrKwUAL`) & create `Alex Director` in parent role `Director, Direct Sales` (`00EgK00000BLrKmUAL`) via `sf data` CLI | **100% Automated (CLI)** |
| **2. Opportunity Schema & Path** | Retrieve live baseline (`OpportunityStage`, `Opportunity_Record_Page`, `Opportunity Layout`, `PathAssistantSettings`), deploy custom fields, `Standard_NDA_Process` + `Standard_NDA` (default) & `Two_Level_Contract_Process` + `Two_Level_Contract`, Validation Rule, & `Two_Level_Contract_Path` | **100% Automated (SFDX Deploy)** |
| **3. Flows & Quick Action** | Author and deploy active metadata for `Opp_Complete_Data_Prep` (Screen Flow + `Opportunity.Complete_Data_Prep` Action) and `Sign_Request_Sync_Opportunity_Path` (Record-Triggered Flow) + Apex verification test | **100% Automated (SFDX Deploy)** |
| **4. Interactive `.docx` Template** | Generate styled, lightweight OpenXML `docs/Test_Mutual_NDA_2Level.docx` (zero embedded fonts) with Stage 2 contract terms table, signatory table (`Role` / `Internal_Signer__r.UserRole.Name`), and `[[!SIGN_PLACEHOLDER_INTERNAL!]]` & `[[!SIGN_PLACEHOLDER_CUSTOMER!]]` | **100% Automated (Python)** |
| **5. Butler CRM Config Records** | Create & link `DS_Internal_Hierarchy_Signer`, `Mutual NDA 2-Level` Doc Config + 3 `DocConfig_Datasource__c` rows, `NDA_TwoLevel_Sign_Template` (`GmailBridgeEmailSender`) + 2 sequential `Stakeholder__c` rows, `Opportunity Mutual NDA Pack`, `Pack_DocConfig__c`, and `Send_Mutual_NDA_2Level` Actionable | **100% Automated (CLI / Apex)** |
| **6. Lightning Page Tab Wiring** | Update `Opportunity_Record_Page.flexipage-meta.xml` so `Butler Preview` shows on non-`Two_Level_Contract` records (`Standard_NDA` default) and `Mutual NDA (2-Level)` shows on `Two_Level_Contract` records (`VIEW_THEN_SAVE`), pre-filled with exact `docConfigId` & `packDocConfigs` | **100% Automated (SFDX Deploy)** |
| **7. PDF Butler Cloud Mapping** | Click **Open PDF Butler** on `Mutual NDA 2-Level` to upload `docs/Test_Mutual_NDA_2Level.docx`, map the 2 `SIGN_PLACEHOLDER` + merge/`TITLE` Config Types to `eu1.pdfbutler.com`, and click **Save to Server** | **1 Manual Step (~60 sec)** *(Required because `eu1.pdfbutler.com` compiles templates via your browser OAuth session)* |

---

### Exact Execution Waves (Zero Risk to Existing 1-Signer Setup)

#### Wave 0 — Retrieve Current Baseline (No Overwrites)
* Run `sf project retrieve start` on `Butler_Dev` for:
  * `StandardValueSet:OpportunityStage`
  * `FlexiPage:Opportunity_Record_Page`
  * `Layout:Opportunity-Opportunity Layout`
  * `Settings:PathAssistant`
* **Why first:** Preserves all existing Opportunity picklist values, your current `Butler Preview` tab, and page buttons before appending new metadata.

#### Wave 1 — Role Hierarchy & Internal Manager User
* Update `Sumit Gupta` (`005gK0000AA5wZxQQJ`) $\rightarrow$ `UserRoleId = 00EgK00000BLrKwUAL` (`Eastern Sales Team`).
* Create `Alex Director` (`UserLicense = Salesforce`, `Profile = System Administrator` or `Standard User` + Butler User Perm Sets, `UserRoleId = 00EgK00000BLrKmUAL` `Director, Direct Sales`, `Email = skgsummo5+director@gmail.com`).
* Link `Sumit Gupta.ManagerId = Alex Director.Id`.

#### Wave 2 — Schema, Dual Record Types, Validation Rule & Path Deploy
* Deploy in one SFDX bundle:
  * `PathAssistantSettings` (`pathAssistantEnabled = true`)
  * `OpportunityStage.standardValueSet-meta.xml` adding `Data & Prep`, `Internal Signing`, `Customer Signing`, `Contract Executed`
  * 4 custom fields on `Opportunity`: `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, `Internal_Signer__c`, `Data_Prep_Completed__c`
  * Dual processes & record types: `Standard_NDA_Process` + `Standard_NDA` (set as Profile **Default** for existing 1-level workflow) and `Two_Level_Contract_Process` + `Two_Level_Contract` (non-default for new 2-level Path)
  * `ValidationRule` (`Require_Data_Prep_Button`) blocking manual skips into `Internal Signing` without completed data + `Complete Data Prep`
  * `PathAssistant` (`Two_Level_Contract_Path`) with Key Fields & Guidance per stage and celebration enabled on `Contract Executed`
* Assign both Record Type visibilities to System Administrator / Standard User profiles (`Standard_NDA` as default).

#### Wave 3 — Active Flows, Quick Action & Layout
* Deploy `Opp_Complete_Data_Prep.flow-meta.xml` (`Screen Flow`, `status = Active`):
  * Checks required fields + Primary `OpportunityContactRole` (`IsPrimary = true` with non-blank `Contact.Email`)
  * Reads `Opportunity.Owner.UserRole.ParentRoleId` $\rightarrow$ queries active `User` in that parent role (with `Owner.ManagerId` fallback)
  * Updates `Internal_Signer__c`, `Data_Prep_Completed__c = true`, and `StageName = 'Internal Signing'`
* Deploy `Opportunity.Complete_Data_Prep.quickAction-meta.xml` + add it to `Opportunity-Opportunity Layout` and `Opportunity_Record_Page` highlight panel.
* Deploy `Sign_Request_Sync_Opportunity_Path.flow-meta.xml` (`RecordAfterSave` on `cadmus_sign2__Sign_request__c`, `status = Active`):
  * Filters to `Opportunity__c != null` and `Total_Nr_of_Signers__c = 2` (or `Request_template__c = NDA_TwoLevel_Sign_Template`)
  * `Signed__c = 1` & `Status__c = 'Pending'` $\rightarrow$ Opportunity `StageName = 'Customer Signing'`
  * `Status__c = 'Finished'` $\rightarrow$ Opportunity `StageName = 'Contract Executed'`
* Deploy an Apex test (`TwoLevelSigningFlowsTest`) to validate the Validation Rule, Role Hierarchy lookup, and `Sign_Request_Sync_Opportunity_Path` Flow stage transitions automatically.

#### Wave 4 — Interactive `.docx` Generation + Butler CRM Records
* Generate styled, lightweight `docs/Test_Mutual_NDA_2Level.docx` via Python (`zipfile` OpenXML with zero embedded fonts) containing structured Commercial Terms & Signatories tables (all Stage 2 fields, Role Hierarchy title, and Primary Contact details) plus `[[!SIGN_PLACEHOLDER_INTERNAL!]]` & `[[!SIGN_PLACEHOLDER_CUSTOMER!]]`.
* Run idempotent setup script in `Butler_Dev` via `sf apex run` to insert (if not present) and print exact IDs for:
  * `DS_Internal_Hierarchy_Signer` (Opportunity + Stage 2 fields + `Internal_Signer__r.UserRole.Name`)
  * `Mutual NDA 2-Level` Doc Config + 3 `DocConfig_Datasource__c` records
  * `NDA_TwoLevel_Sign_Template` (`Email_Sender_Overwrite_Class__c = 'GmailBridgeEmailSender'`) + Stakeholder `Order 1` (`Internal_Signer__c`) & Stakeholder `Order 2` (`DS_Signer_PrimaryContact`)
  * `Opportunity Mutual NDA Pack` + `Pack_DocConfig__c` + `Send_Mutual_NDA_2Level` (`SIGN Butler` RT, `AFTER`, `cadmus_sign2.Actionable_SignButlerSilent`)

#### Wave 5 — Finalize `Opportunity_Record_Page` & Run Checks
* Update `Opportunity_Record_Page` with component visibility rules:
  * **`Butler Preview`** (1-Level): visible when `RecordType.DeveloperName != 'Two_Level_Contract'`
  * **`Mutual NDA (2-Level)`**: visible when `RecordType.DeveloperName = 'Two_Level_Contract'`, wired to the new `CustomerDocumentConfigId__c` & `Customer_Pack_Id__c` (`deliveryTypeOverwrite = VIEW_THEN_SAVE`).
* Run Apex test suite (`GmailBridgeEmailSenderTest` + `TwoLevelSigningFlowsTest`) to confirm all tests pass.

#### Wave 6 — Your Single ~60-Second Action & End-to-End Test
1. Open **`Mutual NDA 2-Level`** in `Butler_Dev` → click **Open PDF Butler** → upload `docs/Test_Mutual_NDA_2Level.docx`, map the Config Types (`SIGN_PLACEHOLDER` #1 & #2, `TITLE`, Single Value tags), and click **Save to Server**.
2. Create one `Two-Level Contract` Opportunity and run straight through Stages 1 → 5 (`Complete Data Prep` → `Send for 2-Level Signature` → sign as `Alex Director` → sign as Customer → verify `Contract Executed` + `*_signed.pdf` with both signatures).

