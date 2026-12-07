# Two-Level Sequential Signing & Custom Path — Implementation Summary

This document records the complete end-to-end architecture, Salesforce metadata, PDF Butler / SIGN Butler V2 configuration, troubleshooting fixes, and verification results for the **Two-Level Sequential Signing (`Two_Level_Contract`)** workflow in **`Butler_Dev` (`00DgK00000h7y3VUAQ`)**.

The implementation was built as a **parallel, non-destructive track** alongside the existing 1-level signing process (`Standard_NDA`), so existing 1-level Opportunity signing remains completely unaffected.

---

## Table of Contents
1. [Solution Overview & Architecture](#1-solution-overview--architecture)
2. [Dual-Track Isolation (Zero Regression on 1-Level Signing)](#2-dual-track-isolation-zero-regression-on-1-level-signing)
3. [Component-by-Component Implementation](#3-component-by-component-implementation)
   - [3.1 Role Hierarchy & Users](#31-role-hierarchy--users)
   - [3.2 Opportunity Data Model, Stages, Path & Validation](#32-opportunity-data-model-stages-path--validation)
   - [3.3 Automation Flows & Quick Action](#33-automation-flows--quick-action)
   - [3.4 Interactive Word Template (`.docx`)](#34-interactive-word-template-docx)
   - [3.5 PDF Butler & SIGN Butler V2 Configuration](#35-pdf-butler--sign-butler-v2-configuration)
   - [3.6 Lightning Record Page (`Opportunity_Record_Page`)](#36-lightning-record-page-opportunity_record_page)
   - [3.7 Gmail Signing Email Delivery (`GmailBridgeEmailSender`)](#37-gmail-signing-email-delivery-gmailbridgeemailsender)
4. [Issues Resolved During Implementation](#4-issues-resolved-during-implementation)
5. [Verification & End-to-End Evidence](#5-verification--end-to-end-evidence)
6. [Complete Repository Inventory](#6-complete-repository-inventory)

---

## 1. Solution Overview & Architecture

For **`Two_Level_Contract`** Opportunities, a sales representative follows a gated 5-stage Custom Path that automates Role Hierarchy internal approver assignment, document generation, sequential 2-signer routing, and final Path completion:

1. **Prospecting:** Rep links an **Account** and adds a primary customer Contact under **Contact Roles** (`IsPrimary = true`).
2. **Data & Prep (Gated Stage):** Rep fills **Amount**, **Agreement Start Date**, and **Agreement Term (Months)**, then clicks the **Complete Data Prep** Quick Action (`Opp_Complete_Data_Prep` Screen Flow). The flow validates all prerequisites, walks up the **Role Hierarchy** (parent Role active user, falling back to `Owner.ManagerId`), stamps **`Internal_Signer__c`** and **`Data_Prep_Completed__c = true`**, and advances the Path to **`Internal Signing`**.
   - Direct manual stage skipping is blocked by the **`Require_Data_Prep_Button`** validation rule.
3. **Internal Signing (Order 1):** Rep opens the **`Mutual NDA (2-Level)`** tab and clicks **`Send for 2-Level Signature`**. PDF Butler generates the contract (`Mutual NDA 2-Level`), saves it to Opportunity Files, and triggers `Send_Mutual_NDA_2Level` (`Actionable_SignButlerSilent`). SIGN Butler emails **Order 1 (`Internal_Signer__c`)** first.
4. **Customer Signing (Order 2 — Auto-Triggered):** As soon as Order 1 signs, SIGN Butler automatically emails **Order 2 (`OpportunityContactRole` Primary Contact)**, and **`Sign_Request_Sync_Opportunity_Path`** automatically moves the Opportunity Path from `Internal Signing` → **`Customer Signing`**.
5. **Contract Executed (Auto-Completed):** Once Order 2 signs, SIGN Butler marks the Sign Request `Finished` (`2/2`), writes the cryptographically signed `*_signed.pdf` to Opportunity Files, emails completion confirmations, and **`Sign_Request_Sync_Opportunity_Path`** automatically closes/wins the Opportunity at **`Contract Executed`**.

```mermaid
flowchart LR
    S1["1. Prospecting<br/>Account + Primary Contact Role"] --> S2["2. Data & Prep<br/>Fill Amount, Start Date, Term"]
    S2 -->|"Click Complete Data Prep<br/>(Validation Rule enforced)"| F1["Opp_Complete_Data_Prep Flow<br/>Resolve Role Hierarchy Internal_Signer__c"]
    F1 --> S3["3. Internal Signing<br/>Send for 2-Level Signature"]
    S3 -->|"PDF Butler + Actionable_SignButlerSilent"| SR["Sign_request__c (2 Signers)"]
    SR -->|"Order 1 Signs (SIG001)"| F2["Sign_Request_Sync_Opportunity_Path<br/>Status=Pending, Signed=1"]
    F2 --> S4["4. Customer Signing<br/>Order 2 Email Sent Automatically"]
    S4 -->|"Order 2 Signs (SIG002)"| F3["Sign_Request_Sync_Opportunity_Path<br/>Status=Finished (2/2)"]
    F3 --> S5["5. Contract Executed<br/>Signed *_signed.pdf in Files"]
```

```mermaid
sequenceDiagram
    autonumber
    actor Rep as Sumit Gupta (Eastern Sales Team)
    participant Opp as Opportunity (Two_Level_Contract)
    participant Flow as Salesforce Flows
    participant PB as PDF Butler + SIGN Butler
    actor Mgr as Alex Director (Order 1)
    actor Cust as Customer Contact (Order 2)

    Rep->>Opp: Link Account + Primary OpportunityContactRole
    Rep->>Opp: Move to Data & Prep, fill Amount, Start Date, Term
    Rep->>Flow: Click "Complete Data Prep" Quick Action
    Flow->>Opp: Resolve Parent Role -> set Internal_Signer__c, Data_Prep_Completed__c=true, Stage="Internal Signing"
    Rep->>PB: Open "Mutual NDA (2-Level)" tab -> Click "Send for 2-Level Signature"
    PB->>Opp: Save unsigned PDF to Files + create Sign_request__c (Draft -> Pending)
    PB->>Mgr: Email Order 1 signing link via GmailBridgeEmailSender
    Mgr->>PB: Consent + Sign (SIG001)
    PB->>Opp: Update Sign_request__c (Status="Pending", Signed__c=1)
    Flow->>Opp: Sync StageName -> "Customer Signing"
    PB->>Cust: Email Order 2 signing link automatically
    Cust->>PB: Consent + Sign (SIG002)
    PB->>Opp: Save "*_signed.pdf" to Files + set Status="Finished" (2/2)
    Flow->>Opp: Sync StageName -> "Contract Executed" (Closed Won)
```

---

## 2. Dual-Track Isolation (Zero Regression on 1-Level Signing)

| Layer | Standard 1-Level Track (Untouched) | New 2-Level Track |
| :--- | :--- | :--- |
| **Opportunity Record Type** | `Standard_NDA` *(Default)* | `Two_Level_Contract` |
| **Sales Process (`BusinessProcess`)** | `Standard_NDA_Process` | `Two_Level_Contract_Process` |
| **Custom Path (`PathAssistant`)** | Standard Opportunity Path | `Two_Level_Contract_Path` |
| **Validation Rule** | Does **not** fire (`RecordType.DeveloperName != "Two_Level_Contract"`) | `Require_Data_Prep_Button` enforced on `Internal Signing` |
| **FlexiPage Tab (`Opportunity_Record_Page`)** | **`Butler Preview`** visible when `RecordType.DeveloperName != Two_Level_Contract` | **`Mutual NDA (2-Level)`** visible when `RecordType.DeveloperName == Two_Level_Contract` |
| **Preview Button & Mode** | `Preview PDF` (`BASE64`) | `Send for 2-Level Signature` (`VIEW_THEN_SAVE`) |
| **Doc Config** | `NDA Agreement` (`a05gK0000Ah9LmQQQU`) | `Mutual NDA 2-Level` (`a05gK0000ApoCAUQQ2`) |
| **PDF Butler Pack** | `Opportunity NDA Pack` (`00DgK00000h7y3V_a07gK00001BEbXx`) | `Opportunity Mutual NDA Pack` (`00DgK00000h7y3V_a07gK00001BdeZ2`) |
| **Sign Request Template** | `NDA_Sign_Template` (`a0FgK00000GFP89UAH`, 1 Stakeholder) | `NDA_TwoLevel_Sign_Template` (`a0FgK00000GHWlRUAX`, 2 Sequential Stakeholders) |

---

## 3. Component-by-Component Implementation

### 3.1 Role Hierarchy & Users

| User | User ID | Email | Role | Manager |
| :--- | :--- | :--- | :--- | :--- |
| **Sumit Gupta** *(Sales Rep / Opp Owner)* | `005gK0000AA5wZxQQJ` | `skgsummo5@gmail.com` | `Eastern Sales Team` (`00EgK00000BLrKwUAL`) | `Alex Director` |
| **Alex Director** *(Order 1 Internal Signer)* | `005gK0000Aq4YWHQQ2` | `skgsummo5+director@gmail.com` | `Director, Direct Sales` (`00EgK00000BLrKmUAL`) | — |

### 3.2 Opportunity Data Model, Stages, Path & Validation

All Salesforce configuration metadata is stored cleanly in SFDX source format under `force-app/main/default/`:

* **Path Assistant Setting:** [PathAssistant.settings-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/settings/PathAssistant.settings-meta.xml) enables `pathAssistantEnabled = true`.
* **Stages Added to [OpportunityStage.standardValueSet-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/standardValueSets/OpportunityStage.standardValueSet-meta.xml):**
  * `Data & Prep` (`20%`, `Pipeline`, Open)
  * `Internal Signing` (`60%`, `Pipeline`, Open)
  * `Customer Signing` (`80%`, `Pipeline`, Open)
  * `Contract Executed` (`100%`, `Closed`, `closed = true`, `won = true`)
* **Custom Fields on `Opportunity`:**
  * [Agreement_Start_Date__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Agreement_Start_Date__c.field-meta.xml) (`Date`) — effective start date for Stage 2 prep and PDF merge.
  * [Agreement_Term_Months__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Agreement_Term_Months__c.field-meta.xml) (`Number(3,0)`) — contract duration in months.
  * [Internal_Signer__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Internal_Signer__c.field-meta.xml) (`Lookup(User)`) — Order 1 internal approver stamped by Flow from the Role Hierarchy.
  * [Data_Prep_Completed__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Data_Prep_Completed__c.field-meta.xml) (`Checkbox`, default `false`) — stamped `true` only by `Opp_Complete_Data_Prep`.
  * [Internal_Signed_Completed__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Internal_Signed_Completed__c.field-meta.xml) (`Checkbox`, default `false`) — stamped `true` only by `Sign_Request_Sync_Opportunity_Path` when Order 1 signs.
  * [Customer_Signed_Completed__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/fields/Customer_Signed_Completed__c.field-meta.xml) (`Checkbox`, default `false`) — stamped `true` only by `Sign_Request_Sync_Opportunity_Path` when Order 2 finishes.
* **Sales Processes & Record Types:**
  * [Standard_NDA_Process](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/businessProcesses/Standard_NDA_Process.businessProcess-meta.xml) → [Standard_NDA](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/recordTypes/Standard_NDA.recordType-meta.xml)
  * [Two_Level_Contract_Process](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/businessProcesses/Two_Level_Contract_Process.businessProcess-meta.xml) → [Two_Level_Contract](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/recordTypes/Two_Level_Contract.recordType-meta.xml) (`Prospecting`, `Data & Prep`, `Internal Signing`, `Customer Signing`, `Contract Executed`, `Closed Lost`)
* **Validation Rules:**
  * [Require_Data_Prep_Button](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/validationRules/Require_Data_Prep_Button.validationRule-meta.xml): blocks entering `Internal Signing`, `Customer Signing`, or `Contract Executed` on `Two_Level_Contract` unless `Data_Prep_Completed__c == true` and `Amount`, `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, and `Internal_Signer__c` are populated.
  * [Enforce_Two_Level_Path_Progression](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Opportunity/validationRules/Enforce_Two_Level_Path_Progression.validationRule-meta.xml): enforces strict forward-only progression on `Two_Level_Contract`—blocks any backward rollback (`Contract Executed` → `Data & Prep`, `Customer Signing` → `Internal Signing`, `Internal Signing` → `Data & Prep`, `Data & Prep` → `Prospecting`), locks terminal stages (`Contract Executed`, `Closed Lost`), and prevents manually skipping into `Customer Signing` (`Internal_Signed_Completed__c`) or `Contract Executed` (`Customer_Signed_Completed__c`).
* **Custom Path ([Two_Level_Contract_Path](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/pathAssistants/Two_Level_Contract_Path.pathAssistant-meta.xml)):**
  Configures stage-specific **Key Fields** and **Guidance for Success** across all 5 active stages (`Prospecting` → `Data & Prep` → `Internal Signing` → `Customer Signing` → `Contract Executed`).
* **Page Layout & Security:**
  * [Opportunity-Opportunity Layout](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/layouts/Opportunity-Opportunity%20Layout.layout-meta.xml) adds the **`Two-Level Contract Prep`** section (`Agreement_Start_Date__c`, `Agreement_Term_Months__c`, `Internal_Signer__c`, plus read-only `Data_Prep_Completed__c`, `Internal_Signed_Completed__c`, `Customer_Signed_Completed__c`) and includes **`Opportunity.Complete_Data_Prep`**.
  * [Two_Level_Contract_Access](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/permissionsets/Two_Level_Contract_Access.permissionset-meta.xml) Permission Set (plus `Admin` and `Standard` profile record type visibilities) grants FLS on all 6 custom fields and visibility on both Record Types. Assigned to both `Sumit Gupta` and `Alex Director`.

### 3.3 Automation Flows & Quick Action

* **Quick Action:** [Opportunity.Complete_Data_Prep](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/quickActions/Opportunity.Complete_Data_Prep.quickAction-meta.xml) launches `Opp_Complete_Data_Prep`.
* **Screen Flow — [Opp_Complete_Data_Prep](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/flows/Opp_Complete_Data_Prep.flow-meta.xml) (`SystemModeWithoutSharing`):**
  1. Queries `Opportunity` (`Id = recordId`) and primary `OpportunityContactRole` (`IsPrimary = true`).
  2. Checks `Amount`, `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, and Primary Contact Role presence; if any is missing, displays `Screen_Missing_Data`.
  3. Queries Opportunity Owner (`User`) → looks up Owner's `UserRole` → finds an active `User` in `ParentRoleId`.
  4. If no active Parent Role user exists, falls back to `Get_Opp_Owner.ManagerId`; if neither exists, displays `Screen_Missing_Hierarchy_User`.
  5. Stamps `Internal_Signer__c`, `Data_Prep_Completed__c = true`, and `StageName = "Internal Signing"`, then shows `Screen_Prep_Complete`.
* **Record-Triggered After-Save Flow — [Sign_Request_Sync_Opportunity_Path](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/flows/Sign_Request_Sync_Opportunity_Path.flow-meta.xml):**
  * **Trigger:** `cadmus_sign2__Sign_request__c` on **Update** when `Opportunity__c != null` and `cadmus_sign2__Total_Nr_of_Signers__c == 2`.
  * **Branch 1 (`All_Signers_Finished`):** When `cadmus_sign2__Status__c == "Finished"`, stamps `Internal_Signed_Completed__c = true`, `Customer_Signed_Completed__c = true`, and updates `Opportunity.StageName` → `"Contract Executed"` (if not already `"Contract Executed"`).
  * **Branch 2 (`Internal_Signer_Completed`):** When `cadmus_sign2__Status__c == "Pending"` and `cadmus_sign2__Signed__c == 1`, stamps `Internal_Signed_Completed__c = true` and updates `Opportunity.StageName` from `"Internal Signing"` → `"Customer Signing"`.

### 3.4 Interactive Word Template (`.docx`)

* **File:** [Test_Mutual_NDA_2Level.docx](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/Test_Mutual_NDA_2Level.docx)
* Designed with an interactive Commercial Terms Summary table, Confidentiality & Execution Clauses reflecting Stage 2 inputs, and a dual-column Signature Execution Table.
* Contains **15 unique merge placeholders**, each appearing **exactly once** in the document body so PDF Butler Builder saves with **zero warnings and zero errors**:
  * **Agreement & Stage 2 Prep:** `[[!TODAY_DATE!]]`, `[[!ACCOUNT_NAME!]]`, `[[!OPP_NAME!]]`, `[[!OPP_AMOUNT!]]`, `[[!AGREEMENT_START_DATE!]]`, `[[!AGREEMENT_TERM_MONTHS!]]`, `[[!OPP_CLOSE_DATE!]]`
  * **Order 1 Internal Signer:** `[[!INTERNAL_NAME!]]`, `[[!INTERNAL_ROLE!]]`, `[[!INTERNAL_EMAIL!]]`, `[[!SIGN_PLACEHOLDER_INTERNAL!]]`
  * **Order 2 Customer Signer:** `[[!CONTACT_NAME!]]`, `[[!CONTACT_ROLE!]]`, `[[!CONTACT_EMAIL!]]`, `[[!SIGN_PLACEHOLDER_CUSTOMER!]]`
* Both `[[!SIGN_PLACEHOLDER_INTERNAL!]]` and `[[!SIGN_PLACEHOLDER_CUSTOMER!]]` sit in standalone `<w:p>` paragraphs for reliable SIGN Butler coordinate detection.

### 3.5 PDF Butler & SIGN Butler V2 Configuration

Verified live records in **`Butler_Dev` (`00DgK00000h7y3VUAQ`)**:

1. **Data Sources (`cadmus_core__Data_Source__c`):**
   * **`DS_Internal_Hierarchy_Signer`** (`a03gK00001H5FDHQA3`, `00DgK00000h7y3V_a03gK00001H5FDH`, `Single sObject`):
     ```sql
     SELECT Id, Name, Amount, CloseDate, Account.Name,
            Agreement_Start_Date__c, Agreement_Term_Months__c,
            Internal_Signer__c, Internal_Signer__r.FirstName,
            Internal_Signer__r.LastName, Internal_Signer__r.Name,
            Internal_Signer__r.Email, Internal_Signer__r.UserRole.Name
     FROM Opportunity
     WHERE Id = :recordId
     ```
   * **`DS_Signer_PrimaryContact`** (`a03gK00001GfzyjQAB`, `00DgK00000h7y3V_a03gK00001Gfzyj`, `Single sObject` — extended to also select `Role` for `[[!CONTACT_ROLE!]]`):
     ```sql
     SELECT Id, Role, ContactId, Contact.FirstName, Contact.LastName,
            Contact.Name, Contact.Email
     FROM OpportunityContactRole
     WHERE OpportunityId = :recordId AND IsPrimary = true
     LIMIT 1
     ```

2. **Doc Config (`cadmus_core__Doc_Config__c`):**
   * **`Mutual NDA 2-Level`** (`a05gK0000ApoCAUQQ2`)
   * `CustomerDocumentConfigId`: `3586beee-e436-4cab-9114-b33d2229b4c1`
   * `Delivery_option`: `FILES`
   * `Document_Title`: `Mutual NDA - [[!ACC_NAME!]] - [[!TITLE_OPP_NAME!]]`
   * Configured inside PDF Butler Builder with `SINGLE` / `DATE` / `CURRENCY` / `NUMBER` ConfigTypes for the `.docx` body, **`TITLE`** ConfigTypes for `[[!ACC_NAME!]]` and `[[!TITLE_OPP_NAME!]]`, and two **`SIGN_BUTLER`** placeholders (`SIGN_INTERNAL` → `[[!SIGN_PLACEHOLDER_INTERNAL!]]`, `SIGN_CUSTOMER` → `[[!SIGN_PLACEHOLDER_CUSTOMER!]]`).

3. **Sign Request Template & Sequential Stakeholders:**
   * **`NDA_TwoLevel_Sign_Template`** (`a0FgK00000GHWlRUAX`, `Customer_Template_Id = 00DgK00000h7y3V_a0FgK00000GHWlR`):
     * `Lookup_object_name__c`: `Opportunity__c` (`Lookup_field_name__c`: `Name`)
     * `Email_Sender_Overwrite_Class__c`: `GmailBridgeEmailSender`
     * `Certificate_Required__c`: `false` *(avoids `COC License Required` on this org license tier)*
     * `Manual_Sign_Automapping__c`: `true`, `Sign_Request_Url_One_Click_Expiry__c`: `true`, `Attachment_type__c`: `File`
   * **Stakeholder Order 1 — Internal Manager (`a0GgK00000FoijZUAR`, `S-000000001`):**
     * `Signature_order__c = 1`, `Role__c = Signer`, `Sign_method__c = Scribble;Handwritten`
     * Datasource: `DS_Internal_Hierarchy_Signer` (`a03gK00001H5FDHQA3`)
     * Fields: `Id_field = Internal_Signer__c`, `First_name = Internal_Signer__r.FirstName`, `Last_name = Internal_Signer__r.LastName`, `Email = Internal_Signer__r.Email`, `Language = &en`
   * **Stakeholder Order 2 — Customer Contact (`a0GgK00000FoijaUAB`, `S-000000002`):**
     * `Signature_order__c = 2`, `Role__c = Signer`, `Sign_method__c = Scribble;Handwritten`
     * Datasource: `DS_Signer_PrimaryContact` (`a03gK00001GfzyjQAB`)
     * Fields: `Id_field = ContactId`, `First_name = Contact.FirstName`, `Last_name = Contact.LastName`, `Email = Contact.Email`, `Language = &en`

4. **Pack & Actionable:**
   * **`Opportunity Mutual NDA Pack`** (`a07gK00001BdeZ2QAJ`, `Customer_Pack_Id = 00DgK00000h7y3V_a07gK00001BdeZ2`, `Active = true`) linked to `Mutual NDA 2-Level`.
   * **`Send_Mutual_NDA_2Level`** (`a00gK00001asrWkQAI`, `Active = true`, `When = AFTER`):
     * `cadmus_core__Class__c`: `cadmus_sign2.Actionable_SignButlerSilent`
     * `cadmus_sign2__Sign_request_template__c`: `a0FgK00000GHWlRUAX`
     * `cadmus_core__Email_Hide_User_Signature__c`: `true`

### 3.6 Lightning Record Page (`Opportunity_Record_Page`)

Updated [Opportunity_Record_Page.flexipage-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/flexipages/Opportunity_Record_Page.flexipage-meta.xml) with record-type conditional tab visibility and Dynamic Actions:

* **Dynamic Actions (`force:highlightsPanel` with `enableActionsConfiguration = true`):**
  * **`Opportunity.Complete_Data_Prep`** is shown **only** when `RecordType.DeveloperName == "Two_Level_Contract" AND Data_Prep_Completed__c == false AND StageName == "Data & Prep"`. As soon as `Complete Data Prep` finishes (`Data_Prep_Completed__c = true`, `StageName = "Internal Signing"`), the button disappears automatically from the Highlights Panel.
  * Standard actions (`Edit`, `Global.NewTask`, `Global.LogACall`, `Global.NewEvent`, `Global.SendEmail`, `ChangeRecordType`, `Clone`, `Delete`, `ChangeOwnerOne`, `Share`) remain visible for both record types.
* **`Butler Preview` tab** (`flexipage_tab`): visible when `{!Record.RecordType.DeveloperName} NE Two_Level_Contract` — runs the existing 1-level `NDA Agreement` / `Opportunity NDA Pack`.
* **`Mutual NDA (2-Level)` tab** (`flexipage_tab_two_level`): visible when `{!Record.RecordType.DeveloperName} EQUAL Two_Level_Contract` — renders `cadmus_core:LC_PreviewComponent` (`cadmus_core_LC_PreviewComponent2`) with:
  * `docConfigId`: `3586beee-e436-4cab-9114-b33d2229b4c1`
  * `packDocConfigs`: `00DgK00000h7y3V_a07gK00001BdeZ2`
  * `deliveryTypeOverwrite`: `VIEW_THEN_SAVE`
  * `buttonActionText`: `Send for 2-Level Signature`

### 3.7 Gmail Signing Email Delivery (`GmailBridgeEmailSender`)

Signing and completion emails for both Order 1 and Order 2 are dispatched via [GmailBridgeEmailSender](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/classes/GmailBridgeEmailSender.cls) (`cadmus_sign2.IEmailSender`), configured in [Gmail_Bridge_Config__c](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/objects/Gmail_Bridge_Config__c/Gmail_Bridge_Config__c.object-meta.xml) (`Active__c = true`) to POST JSON payloads to the Google Apps Script web app, follow its `302` redirect to `script.googleusercontent.com`, resolve `targetObjectId` (`Contact` / `User` / `Lead`) recipients, and enqueue an `AsyncDispatcher` fallback whenever a caller runs after uncommitted DML.

---

## 4. Issues Resolved During Implementation

| Issue Encountered | Root Cause | Optimal Fix Applied |
| :--- | :--- | :--- |
| **`[[!CONTACT_ROLE!]]` static text question** | The original `DS_Signer_PrimaryContact` SOQL omitted the `Role` field on `OpportunityContactRole`. | Updated `DS_Signer_PrimaryContact` (`a03gK00001GfzyjQAB`) SOQL to select `Role`, enabling dynamic per-deal merge of the customer's role. |
| **Save to Server duplicate-tag warnings & missing `[[!SIGN_PLACEHOLDER_INTERNAL!]]`** | Multiple occurrences of merge tags across body/tables plus missing `SIGN_INTERNAL` placeholder text in an earlier draft `.docx`. | Rebuilt `docs/Test_Mutual_NDA_2Level.docx` cleanly so every `[[!...!]]` tag appears once and both `SIGN_PLACEHOLDER_*` tags sit in clean standalone paragraphs. |
| **`Error: COC License Required`** (draft Sign Request `a0EgK00000BhOITUA3`) | `NDA_TwoLevel_Sign_Template` (`a0FgK00000GHWlRUAX`) had `cadmus_sign2__Certificate_Required__c = true`, which requires an upgraded CoC license tier. | Set `cadmus_sign2__Certificate_Required__c = false` on `NDA_TwoLevel_Sign_Template` (matching `NDA_Sign_Template`). |
| **`[[!OPP_NAME!]]` stayed unmerged inside the PDF preview body** | `TITLE` ConfigTypes in PDF Butler only substitute into `cadmus_core__Document_Title__c`, not inside the `.docx` document body. Mapping `[[!OPP_NAME!]]` as `TITLE` left the `.docx` body tag unmerged. | Changed `Document_Title__c` on `Mutual NDA 2-Level` to `Mutual NDA - [[!ACC_NAME!]] - [[!TITLE_OPP_NAME!]]`, mapped `[[!TITLE_OPP_NAME!]]` as `TITLE`, and mapped `[[!OPP_NAME!]]` as `SINGLE` for the body table. |

---

## 5. Verification & End-to-End Evidence

### 5.1 Automated Apex Test Suite (`Butler_Dev`)
Verified during deploy **`0AfgK00000clm05SAA`** with `-l RunSpecifiedTests -t TwoLevelSigningFlowsTest -t GmailBridgeEmailSenderTest` (**9/9 Passed, 0 Failures**):

* `TwoLevelSigningFlowsTest`:
  * `validationRuleBlocksSkippingDataPrepOnTwoLevelContract` — **Pass**
  * `validationRuleBlocksRollbacksAndSkipsOnTwoLevelContract` — **Pass**
  * `completeDataPrepFlowResolvesRoleHierarchySigner` — **Pass**
  * `standardNdaOpportunityWorkflowRemainsUnaffected` — **Pass**
* `GmailBridgeEmailSenderTest`:
  * `sendsEmailThroughAppsScriptRedirect` — **Pass**
  * `resolvesEmailFromContactTargetObjectId` — **Pass**
  * `throwsOnUnauthorizedSecretOrHttpError` — **Pass**
  * `throwsWhenConfigIsMissingOrInactive` — **Pass**
  * `handlesEmptyEmailDataAndAsyncFallbackAfterDml` — **Pass**

### 5.2 Live End-to-End Execution (`Apex Two-Level NDA`)
Verified in `Butler_Dev` on Opportunity **`006gK00000TlVpFQAV`** (`Apex Two-Level NDA`, Account `Apex Horizon Corp`, Customer Contact `003gK00001H5vTCQAZ`):

* **Opportunity State After Completion:**
  * `RecordType.DeveloperName`: `Two_Level_Contract`
  * `Amount`: `65000`, `Agreement_Start_Date__c`: `2026-12-07`, `Agreement_Term_Months__c`: `6`
  * `Internal_Signer__c`: `005gK0000Aq4YWHQQ2` (`Alex Director`)
  * `Data_Prep_Completed__c`: `true`
  * `StageName`: **`Contract Executed`**
* **Sign Request (`cadmus_sign2__Sign_request__c`):**
  * `Id`: `a0EgK00000BhPJNUA3` | `Status`: **`Finished`** | `Signed`: **`2 / 2`** | `Error_Message`: `null`
* **Cryptographic Audit Trail (`cadmus_sign2__Audit_Trail__c` — 12 Chained Entries):**
  * `AT-000031` (`12:03:10Z`): `CREATE_SIGN_REQUEST` (`SIG002, SIG001`)
  * `AT-000032` – `AT-000035` (`12:03:10Z` – `12:03:57Z`): `NOTIFICATION_SIGN_SEND` → `EMAIL_SIGN` → `SIGNER_EMAIL_CONSENT` → `SIGNER_EMAIL_SIGNED` for **`SIG001` (`005gK0000Aq4YWHQQ2` — Alex Director)**
  * `AT-000036` – `AT-000039` (`12:03:57Z` – `12:04:58Z`): `NOTIFICATION_SIGN_SEND` → `EMAIL_SIGN` → `SIGNER_EMAIL_CONSENT` → `SIGNER_EMAIL_SIGNED` for **`SIG002` (`003gK00001H5vTCQAZ` — Customer Contact)**
  * `AT-000040` – `AT-000042` (`12:04:58Z`): `DONE_FINISHED` + `NOTIFICATION_FINISHED_SEND` to both `SIG001` and `SIG002`
* **Generated & Executed Files Attached to Opportunity (`ContentDocumentLink`):**
  * Unsigned generated PDF: `Mutual NDA - Apex Horizon Corp - Apex Two-Level NDA.pdf`
  * Fully signed executed PDF: `Mutual NDA - Apex Horizon Corp - Apex Two-Level NDA_signed.pdf`

---

## 6. Complete Repository Inventory

### Documentation & Word Templates (`docs/`)
* [TWO_LEVEL_SIGNING_IMPLEMENTATION_SUMMARY.md](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/TWO_LEVEL_SIGNING_IMPLEMENTATION_SUMMARY.md) *(untracked — this summary)*
* [TWO_LEVEL_SIGNING_PATH_PLAN.md](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/TWO_LEVEL_SIGNING_PATH_PLAN.md) *(untracked — original design & automated plan)*
* [Test_Mutual_NDA_2Level.docx](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/Test_Mutual_NDA_2Level.docx) *(untracked — 2-level interactive Word template)*
* [PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/PDF_AND_SIGN_BUTLER_IMPLEMENTATION_GUIDE.md) *(existing 1-level setup guide)*
* [BUTLER_OBJECTS_AND_USE_CASES.md](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/docs/BUTLER_OBJECTS_AND_USE_CASES.md) *(existing Butler data model reference)*

### Salesforce Metadata (`force-app/main/default/`)
* **Apex Classes (`classes/`):**
  * [GmailBridgeEmailSender.cls](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/classes/GmailBridgeEmailSender.cls) + [GmailBridgeEmailSenderTest.cls](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/classes/GmailBridgeEmailSenderTest.cls) *(committed on `main`)*
  * [TwoLevelSigningFlowsTest.cls](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/classes/TwoLevelSigningFlowsTest.cls) *(untracked)*
* **Flows & Quick Action (`flows/`, `quickActions/`):** *(untracked)*
  * [Opp_Complete_Data_Prep.flow-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/flows/Opp_Complete_Data_Prep.flow-meta.xml)
  * [Sign_Request_Sync_Opportunity_Path.flow-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/flows/Sign_Request_Sync_Opportunity_Path.flow-meta.xml)
  * [Opportunity.Complete_Data_Prep.quickAction-meta.xml](file:///C:/Users/Sumit%20Kr%20Gupta/OneDrive%20-%20Teqfocus%20Solutions%20Pvt.%20Ltd/Documents/FL/Butler/force-app/main/default/quickActions/Opportunity.Complete_Data_Prep.quickAction-meta.xml)
* **Opportunity Schema, Processes, Path & Validation (`objects/Opportunity/`, `pathAssistants/`, `standardValueSets/`, `settings/`):** *(untracked)*
  * Custom fields: `Agreement_Start_Date__c`, `Agreement_Term_Months__c`, `Data_Prep_Completed__c`, `Internal_Signer__c`, `Internal_Signed_Completed__c`, `Customer_Signed_Completed__c`
  * Business processes & Record Types: `Standard_NDA_Process` / `Standard_NDA`, `Two_Level_Contract_Process` / `Two_Level_Contract`
  * Validation Rules: `Require_Data_Prep_Button`, `Enforce_Two_Level_Path_Progression`
  * Path & Stages: `Two_Level_Contract_Path`, `OpportunityStage`, `PathAssistant.settings-meta.xml`
* **UI, Permissions & Profiles (`flexipages/`, `layouts/`, `permissionsets/`, `profiles/`):** *(untracked)*
  * `Opportunity_Record_Page.flexipage-meta.xml`, `Opportunity-Opportunity Layout.layout-meta.xml`, `Two_Level_Contract_Access.permissionset-meta.xml`, `Admin.profile-meta.xml`, `Standard.profile-meta.xml`
* **Gmail Bridge Settings & Remote Sites (`objects/Gmail_Bridge_Config__c/`, `remoteSiteSettings/`):** *(committed on `main`)*
  * `Gmail_Bridge_Config__c` (`Active__c`, `Endpoint_Url__c`, `Secret_Token__c`), `Google_Apps_Script.remoteSite-meta.xml`, `Google_User_Content.remoteSite-meta.xml`
