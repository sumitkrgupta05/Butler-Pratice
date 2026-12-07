/**
 * Unit tests for GmailBridgeEmailSender covering Apps Script redirects,
 * targetObjectId email resolution, secret validation, missing config, and Queueable fallback.
 */
@IsTest
private class GmailBridgeEmailSenderTest {
    private class AppsScriptMock implements HttpCalloutMock {
        private final Integer postStatus;
        private final String finalBody;
        public Integer postCount = 0;
        public Integer getCount = 0;
        public String lastBody;

        public AppsScriptMock(Integer postStatus, String finalBody) {
            this.postStatus = postStatus;
            this.finalBody = finalBody;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            if (req.getMethod() == 'POST') {
                postCount++;
                lastBody = req.getBody();
                res.setStatusCode(postStatus);
                if (postStatus == 302) {
                    res.setHeader('Location', 'https://script.googleusercontent.com/macros/echo?key=test');
                } else {
                    res.setBody(finalBody);
                }
                return res;
            }
            getCount++;
            res.setStatusCode(200);
            res.setBody(finalBody);
            return res;
        }
    }

    private static Gmail_Bridge_Config__c insertValidConfig() {
        Gmail_Bridge_Config__c cfg = new Gmail_Bridge_Config__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Active__c = true,
            Endpoint_Url__c = 'https://script.google.com/macros/s/test-deploy/exec',
            Secret_Token__c = 'test-secret'
        );
        insert cfg;
        return cfg;
    }

    private static cadmus_sign2.UtilClasses.EmailData buildSampleEmailData(String toAddress) {
        cadmus_sign2.UtilClasses.CustomEmailMessage msg = new cadmus_sign2.UtilClasses.CustomEmailMessage();
        msg.toRecipients = new List<String>{ toAddress };
        msg.ccRecipients = new List<String>{ 'cc@gmail.com' };
        msg.subject = 'Please sign your document';
        msg.body = '<p>Sign here</p>';

        cadmus_sign2.UtilClasses.EmailData data = new cadmus_sign2.UtilClasses.EmailData();
        data.mails = new List<cadmus_sign2.UtilClasses.CustomEmailMessage>{ msg };
        return data;
    }

    @IsTest
    static void sendsEmailThroughAppsScriptRedirect() {
        insertValidConfig();
        AppsScriptMock mock = new AppsScriptMock(302, 'OK');
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        cadmus_sign2.UtilClasses.EmailDataResponse res = new GmailBridgeEmailSender().sendEmail(
            buildSampleEmailData('skgsummodev5@gmail.com')
        );
        Test.stopTest();

        System.assertNotEquals(null, res, 'Response wrapper should not be null.');
        System.assertEquals(1, mock.postCount, 'Should send one POST request.');
        System.assertEquals(1, mock.getCount, 'Should follow 302 Location with GET.');
        System.assert(mock.lastBody.contains('skgsummodev5@gmail.com'));
        System.assert(mock.lastBody.contains('test-secret'));
    }

    @IsTest
    static void resolvesEmailFromContactTargetObjectId() {
        insertValidConfig();
        Contact signer = new Contact(LastName = 'Dhoni', Email = 'skgsummodev5@gmail.com');
        insert signer;

        AppsScriptMock mock = new AppsScriptMock(302, 'OK');
        Test.setMock(HttpCalloutMock.class, mock);

        cadmus_sign2.UtilClasses.CustomEmailMessage msg = new cadmus_sign2.UtilClasses.CustomEmailMessage();
        msg.targetObjectId = signer.Id;
        msg.toRecipients = null;
        msg.subject = 'Please sign your document with name Ipl trophy';
        msg.body = '<p>Sign via Contact targetObjectId</p>';

        cadmus_sign2.UtilClasses.EmailData data = new cadmus_sign2.UtilClasses.EmailData();
        data.mails = new List<cadmus_sign2.UtilClasses.CustomEmailMessage>{ msg };

        Test.startTest();
        new GmailBridgeEmailSender().sendEmail(data);
        Test.stopTest();

        System.assertEquals(1, mock.postCount, 'Should send email resolved from Contact targetObjectId.');
        System.assert(mock.lastBody.contains('skgsummodev5@gmail.com'));
    }

    @IsTest
    static void throwsOnUnauthorizedSecretOrHttpError() {
        insertValidConfig();
        Test.setMock(HttpCalloutMock.class, new AppsScriptMock(302, 'Unauthorized'));

        Boolean caughtAuthError = false;
        Test.startTest();
        try {
            new GmailBridgeEmailSender().sendEmail(buildSampleEmailData('skgsummodev5@gmail.com'));
        } catch (GmailBridgeEmailSender.GmailBridgeException ex) {
            caughtAuthError = ex.getMessage().contains('invalid secret');
        }
        Test.stopTest();

        System.assertEquals(true, caughtAuthError, 'Should throw GmailBridgeException on Unauthorized.');
    }

    @IsTest
    static void throwsWhenConfigIsMissingOrInactive() {
        Boolean caughtConfigError = false;
        Test.startTest();
        try {
            new GmailBridgeEmailSender().sendEmail(buildSampleEmailData('skgsummodev5@gmail.com'));
        } catch (GmailBridgeEmailSender.GmailBridgeException ex) {
            caughtConfigError = true;
        }
        Test.stopTest();

        System.assertEquals(true, caughtConfigError, 'Should require active Gmail_Bridge_Config__c.');
    }

    @IsTest
    static void handlesEmptyEmailDataAndAsyncFallbackAfterDml() {
        insertValidConfig();
        AppsScriptMock mock = new AppsScriptMock(200, 'OK');
        Test.setMock(HttpCalloutMock.class, mock);

        GmailBridgeEmailSender sender = new GmailBridgeEmailSender();
        System.assertNotEquals(null, sender.sendEmail(null));
        System.assertNotEquals(null, sender.sendEmail(new cadmus_sign2.UtilClasses.EmailData()));

        Test.startTest();
        insert new Account(Name = 'Bridge DML Fallback Test');
        sender.sendEmail(buildSampleEmailData('skgsummodev5@gmail.com'));
        Test.stopTest();

        System.assertEquals(1, mock.postCount, 'Queueable fallback should send the email after Test.stopTest.');
    }
}
