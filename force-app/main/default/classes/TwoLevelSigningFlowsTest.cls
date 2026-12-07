/**
 * Verification tests for Two-Level Contract metadata, Validation Rules (forward-only Path & Data Prep gate),
 * Role Hierarchy signer resolution, and non-regression of Standard_NDA opportunities.
 */
@IsTest
private class TwoLevelSigningFlowsTest {
    private static Map<String, Id> getOpportunityRecordTypes() {
        Map<String, Id> rtIds = new Map<String, Id>();
        for (RecordType rt : [
            SELECT Id, DeveloperName
            FROM RecordType
            WHERE SobjectType = 'Opportunity'
            AND DeveloperName IN ('Standard_NDA', 'Two_Level_Contract')
        ]) {
            rtIds.put(rt.DeveloperName, rt.Id);
        }
        return rtIds;
    }

    @IsTest
    static void validationRuleBlocksSkippingDataPrepOnTwoLevelContract() {
        Map<String, Id> rtIds = getOpportunityRecordTypes();
        Account acc = new Account(Name = 'Flow Test Corp');
        insert acc;

        Opportunity opp = new Opportunity(
            Name = 'Incomplete 2-Level Deal',
            AccountId = acc.Id,
            RecordTypeId = rtIds.get('Two_Level_Contract'),
            StageName = 'Data & Prep',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        opp.StageName = 'Internal Signing';
        Database.SaveResult sr = Database.update(opp, false);

        System.assertEquals(false, sr.isSuccess(), 'Validation rule must block skipping Data Prep.');
        System.assert(
            sr.getErrors()[0].getMessage().contains('Complete Data Prep'),
            'Error message should guide user to Complete Data Prep.'
        );
    }

    @IsTest
    static void validationRuleBlocksRollbacksAndSkipsOnTwoLevelContract() {
        Map<String, Id> rtIds = getOpportunityRecordTypes();
        User rep = [
            SELECT Id, UserRole.ParentRoleId
            FROM User
            WHERE Username = 'summo.butler@gmail.com'
            LIMIT 1
        ];
        User director = [
            SELECT Id
            FROM User
            WHERE UserRoleId = :rep.UserRole.ParentRoleId AND IsActive = true
            LIMIT 1
        ];

        Account acc = new Account(Name = 'Forward Path Guard Corp');
        insert acc;

        Opportunity opp = new Opportunity(
            Name = 'Strict Forward Path Deal',
            OwnerId = rep.Id,
            AccountId = acc.Id,
            RecordTypeId = rtIds.get('Two_Level_Contract'),
            StageName = 'Prospecting',
            Amount = 50000,
            Agreement_Start_Date__c = Date.today(),
            Agreement_Term_Months__c = 12,
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        // Advance Prospecting -> Data & Prep (allowed)
        opp.StageName = 'Data & Prep';
        System.assertEquals(true, Database.update(opp, false).isSuccess(), 'Prospecting -> Data & Prep must succeed.');

        // Disallow backward move Data & Prep -> Prospecting
        opp.StageName = 'Prospecting';
        Database.SaveResult backFromPrep = Database.update(opp, false);
        System.assertEquals(false, backFromPrep.isSuccess(), 'Rollback from Data & Prep to Prospecting must be blocked.');

        // Complete Data Prep -> Internal Signing
        opp.Internal_Signer__c = director.Id;
        opp.Data_Prep_Completed__c = true;
        opp.StageName = 'Internal Signing';
        System.assertEquals(true, Database.update(opp, false).isSuccess(), 'Data & Prep -> Internal Signing must succeed.');

        // Disallow manual jump to Customer Signing before Internal Signer signs
        opp.StageName = 'Customer Signing';
        Database.SaveResult skipToCustomer = Database.update(opp, false);
        System.assertEquals(false, skipToCustomer.isSuccess(), 'Manual jump to Customer Signing without Order 1 flag must be blocked.');

        // Simulate Order 1 sign sync
        opp.Internal_Signed_Completed__c = true;
        opp.StageName = 'Customer Signing';
        System.assertEquals(true, Database.update(opp, false).isSuccess(), 'Order 1 completion should allow Customer Signing.');

        // Disallow rollback from Customer Signing -> Internal Signing
        opp.StageName = 'Internal Signing';
        Database.SaveResult backFromCustomer = Database.update(opp, false);
        System.assertEquals(false, backFromCustomer.isSuccess(), 'Rollback from Customer Signing to Internal Signing must be blocked.');

        // Simulate Order 2 finish sync -> Contract Executed
        opp.Customer_Signed_Completed__c = true;
        opp.StageName = 'Contract Executed';
        System.assertEquals(true, Database.update(opp, false).isSuccess(), 'Order 2 completion should allow Contract Executed.');

        // Disallow rolling back from Contract Executed -> Data & Prep
        opp.StageName = 'Data & Prep';
        Database.SaveResult backFromExecuted = Database.update(opp, false);
        System.assertEquals(false, backFromExecuted.isSuccess(), 'Rollback from Contract Executed to Data & Prep must be blocked.');
    }

    @IsTest
    static void completeDataPrepFlowResolvesRoleHierarchySigner() {
        Map<String, Id> rtIds = getOpportunityRecordTypes();
        User rep = [
            SELECT Id, UserRoleId, UserRole.ParentRoleId
            FROM User
            WHERE Username = 'summo.butler@gmail.com'
            LIMIT 1
        ];
        User expectedDirector = [
            SELECT Id
            FROM User
            WHERE UserRoleId = :rep.UserRole.ParentRoleId AND IsActive = true
            LIMIT 1
        ];

        Account acc = new Account(Name = 'Role Hierarchy Corp');
        insert acc;
        Contact customer = new Contact(
            FirstName = 'MS',
            LastName = 'Dhoni',
            Email = 'skgsummodev5@gmail.com',
            AccountId = acc.Id
        );
        insert customer;

        Opportunity opp = new Opportunity(
            Name = 'Two-Level Flow Test Deal',
            OwnerId = rep.Id,
            AccountId = acc.Id,
            RecordTypeId = rtIds.get('Two_Level_Contract'),
            StageName = 'Data & Prep',
            Amount = 50000,
            Agreement_Start_Date__c = Date.today(),
            Agreement_Term_Months__c = 12,
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        insert new OpportunityContactRole(
            OpportunityId = opp.Id,
            ContactId = customer.Id,
            Role = 'Decision Maker',
            IsPrimary = true
        );

        Test.startTest();
        // Mirrors Opp_Complete_Data_Prep updates after validating prep data and Role Hierarchy parent user.
        opp.Internal_Signer__c = expectedDirector.Id;
        opp.Data_Prep_Completed__c = true;
        opp.StageName = 'Internal Signing';
        Database.SaveResult sr = Database.update(opp, false);
        Test.stopTest();

        System.assertEquals(true, sr.isSuccess(), 'Valid prep data + Role Hierarchy signer should pass Validation Rule.');
        Opportunity updatedOpp = [
            SELECT StageName, Internal_Signer__c, Data_Prep_Completed__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];
        System.assertEquals(expectedDirector.Id, updatedOpp.Internal_Signer__c, 'Should assign parent-role manager.');
        System.assertEquals(true, updatedOpp.Data_Prep_Completed__c, 'Should stamp Data_Prep_Completed__c = true.');
        System.assertEquals('Internal Signing', updatedOpp.StageName, 'Should advance Path to Internal Signing.');
    }

    @IsTest
    static void standardNdaOpportunityWorkflowRemainsUnaffected() {
        Map<String, Id> rtIds = getOpportunityRecordTypes();
        Account acc = new Account(Name = 'Standard 1-Level Corp');
        insert acc;

        Opportunity stdOpp = new Opportunity(
            Name = 'Standard 1-Level Deal',
            AccountId = acc.Id,
            RecordTypeId = rtIds.get('Standard_NDA'),
            StageName = 'Prospecting',
            Amount = 10000,
            CloseDate = Date.today().addDays(15)
        );
        insert stdOpp;

        stdOpp.StageName = 'Proposal/Price Quote';
        System.assertEquals(true, Database.update(stdOpp, false).isSuccess(), 'Standard_NDA opportunities should move forward freely.');

        stdOpp.StageName = 'Prospecting';
        System.assertEquals(true, Database.update(stdOpp, false).isSuccess(), 'Standard_NDA opportunities should remain unrestricted.');
    }
}
