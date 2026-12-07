/**
 * SIGN Butler V2 IEmailSender implementation that routes outbound signing emails
 * through a Google Apps Script web app running under a personal Gmail account.
 * Configured via the Gmail_Bridge_Config__c hierarchy custom setting.
 */
global without sharing class GmailBridgeEmailSender implements cadmus_sign2.IEmailSender {
    public class GmailBridgeException extends Exception {}

    private static final Integer CALLOUT_TIMEOUT_MS = 30000;

    /**
     * Sends all email messages in the SIGN Butler EmailData payload through the Gmail bridge.
     */
    global cadmus_sign2.UtilClasses.EmailDataResponse sendEmail(
        cadmus_sign2.UtilClasses.EmailData emailData
    ) {
        cadmus_sign2.UtilClasses.EmailDataResponse response = new cadmus_sign2.UtilClasses.EmailDataResponse();
        if (emailData == null || emailData.mails == null || emailData.mails.isEmpty()) {
            System.debug(LoggingLevel.INFO, 'GmailBridgeEmailSender: empty EmailData received.');
            return response;
        }

        Gmail_Bridge_Config__c config = getValidatedConfig();
        Map<Id, String> targetEmails = resolveTargetEmails(emailData.mails);
        List<EmailPayload> payloads = buildPayloads(emailData.mails, targetEmails);
        if (payloads.isEmpty()) {
            System.debug(
                LoggingLevel.WARN,
                'GmailBridgeEmailSender: no valid recipients found across ' + emailData.mails.size() + ' message(s).'
            );
            return response;
        }

        try {
            dispatchAll(payloads, config);
        } catch (System.CalloutException ce) {
            // Recover when invoked after DML or inside an async context lacking Database.AllowsCallouts.
            if (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
                System.enqueueJob(new AsyncDispatcher(payloads));
            } else {
                throw new GmailBridgeException(
                    'Unable to send directly or enqueue Gmail bridge callout: ' + ce.getMessage(),
                    ce
                );
            }
        }

        return response;
    }

    private static Gmail_Bridge_Config__c getValidatedConfig() {
        Gmail_Bridge_Config__c config = Gmail_Bridge_Config__c.getOrgDefaults();
        if (config == null || config.Active__c != true || String.isBlank(config.Endpoint_Url__c)) {
            throw new GmailBridgeException(
                'Gmail_Bridge_Config__c org defaults must be Active with Endpoint_Url__c populated.'
            );
        }
        return config;
    }

    /**
     * Resolves Email addresses for messages that use targetObjectId (Contact, Lead, User)
     * instead of explicit toRecipients.
     */
    private static Map<Id, String> resolveTargetEmails(List<cadmus_sign2.UtilClasses.CustomEmailMessage> messages) {
        Set<Id> contactIds = new Set<Id>();
        Set<Id> leadIds = new Set<Id>();
        Set<Id> userIds = new Set<Id>();

        for (cadmus_sign2.UtilClasses.CustomEmailMessage msg : messages) {
            if (msg == null || String.isBlank(msg.targetObjectId)) {
                continue;
            }
            if (msg.toRecipients != null && !msg.toRecipients.isEmpty()) {
                continue;
            }
            Id targetId = tryParseId(msg.targetObjectId);
            if (targetId == null) {
                continue;
            }
            Schema.SObjectType sObjType = targetId.getSObjectType();
            if (sObjType == Contact.SObjectType) {
                contactIds.add(targetId);
            } else if (sObjType == Lead.SObjectType) {
                leadIds.add(targetId);
            } else if (sObjType == User.SObjectType) {
                userIds.add(targetId);
            }
        }

        Map<Id, String> resolved = new Map<Id, String>();
        if (!contactIds.isEmpty()) {
            for (Contact c : [SELECT Id, Email FROM Contact WHERE Id IN :contactIds]) {
                if (String.isNotBlank(c.Email)) {
                    resolved.put(c.Id, c.Email);
                }
            }
        }
        if (!leadIds.isEmpty()) {
            for (Lead l : [SELECT Id, Email FROM Lead WHERE Id IN :leadIds]) {
                if (String.isNotBlank(l.Email)) {
                    resolved.put(l.Id, l.Email);
                }
            }
        }
        if (!userIds.isEmpty()) {
            for (User u : [SELECT Id, Email FROM User WHERE Id IN :userIds]) {
                if (String.isNotBlank(u.Email)) {
                    resolved.put(u.Id, u.Email);
                }
            }
        }
        return resolved;
    }

    private static Id tryParseId(String rawId) {
        try {
            return Id.valueOf(rawId.trim());
        } catch (Exception e) {
            return null;
        }
    }

    private static List<EmailPayload> buildPayloads(
        List<cadmus_sign2.UtilClasses.CustomEmailMessage> messages,
        Map<Id, String> targetEmails
    ) {
        List<EmailPayload> payloads = new List<EmailPayload>();
        for (cadmus_sign2.UtilClasses.CustomEmailMessage msg : messages) {
            if (msg == null) {
                continue;
            }
            List<String> recipients = new List<String>();
            if (msg.toRecipients != null) {
                for (String addr : msg.toRecipients) {
                    if (String.isNotBlank(addr)) {
                        recipients.add(addr.trim());
                    }
                }
            }
            if (recipients.isEmpty() && String.isNotBlank(msg.targetObjectId)) {
                Id targetId = tryParseId(msg.targetObjectId);
                if (targetId != null && targetEmails.containsKey(targetId)) {
                    recipients.add(targetEmails.get(targetId));
                }
            }
            if (!recipients.isEmpty()) {
                payloads.add(new EmailPayload(msg, recipients));
            }
        }
        return payloads;
    }

    private static void dispatchAll(List<EmailPayload> payloads, Gmail_Bridge_Config__c config) {
        Http transport = new Http();
        for (EmailPayload payload : payloads) {
            sendSingle(transport, payload, config);
        }
    }

    private static void sendSingle(Http transport, EmailPayload payload, Gmail_Bridge_Config__c config) {
        HttpRequest postReq = new HttpRequest();
        postReq.setEndpoint(config.Endpoint_Url__c.trim());
        postReq.setMethod('POST');
        postReq.setHeader('Content-Type', 'application/json');
        postReq.setTimeout(CALLOUT_TIMEOUT_MS);
        postReq.setBody(JSON.serialize(new Map<String, Object>{
            'secret' => config.Secret_Token__c != null ? config.Secret_Token__c : '',
            'to' => payload.toRecipients,
            'cc' => payload.ccRecipients,
            'bcc' => payload.bccRecipients,
            'subject' => String.isNotBlank(payload.subject) ? payload.subject : '(No Subject)',
            'body' => payload.body != null ? payload.body : ''
        }));

        HttpResponse res = transport.send(postReq);
        if (res.getStatusCode() == 302) {
            String location = res.getHeader('Location');
            if (String.isNotBlank(location)) {
                HttpRequest getReq = new HttpRequest();
                getReq.setEndpoint(location);
                getReq.setMethod('GET');
                getReq.setTimeout(CALLOUT_TIMEOUT_MS);
                res = transport.send(getReq);
            }
        }

        validateResponse(res);
    }

    private static void validateResponse(HttpResponse res) {
        Integer code = res.getStatusCode();
        String resBody = res.getBody() != null ? res.getBody().trim() : '';
        if (code >= 400) {
            throw new GmailBridgeException('Gmail Bridge HTTP error ' + code + ': ' + resBody);
        }
        if (resBody.startsWithIgnoreCase('Unauthorized')) {
            throw new GmailBridgeException('Gmail Bridge rejected request: invalid secret token.');
        }
    }

    /**
     * Serializable message DTO for async fallback when direct callouts are blocked.
     */
    public class EmailPayload {
        public List<String> toRecipients;
        public List<String> ccRecipients;
        public List<String> bccRecipients;
        public String subject;
        public String body;

        public EmailPayload(cadmus_sign2.UtilClasses.CustomEmailMessage msg, List<String> resolvedRecipients) {
            this.toRecipients = resolvedRecipients;
            this.ccRecipients = msg.ccRecipients != null ? msg.ccRecipients : new List<String>();
            this.bccRecipients = msg.bccRecipients != null ? msg.bccRecipients : new List<String>();
            this.subject = msg.subject;
            this.body = msg.body;
        }
    }

    /**
     * Queueable worker with Database.AllowsCallouts used when SIGN Butler invokes
     * sendEmail in a transaction with uncommitted DML or without callout permission.
     */
    public class AsyncDispatcher implements Queueable, Database.AllowsCallouts {
        private final List<EmailPayload> payloads;

        public AsyncDispatcher(List<EmailPayload> payloads) {
            this.payloads = payloads;
        }

        public void execute(QueueableContext ctx) {
            Gmail_Bridge_Config__c config = getValidatedConfig();
            dispatchAll(this.payloads, config);
        }
    }
}
