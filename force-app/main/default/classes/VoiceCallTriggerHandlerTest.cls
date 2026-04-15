/**
 * VoiceCallTriggerHandlerTest
 *
 * Test coverage for VoiceCallTriggerHandler and the VoiceCallTrigger.
 * Tests the post-call automation patterns: Task creation on call completion
 * and the TranscriptAnalysisQueueable async job.
 *
 * Note: VoiceCall test data requires Service Cloud Voice to be enabled
 * in the target org. These tests use SeeAllData=false and create
 * test VoiceCall records directly.
 */
@IsTest
private class VoiceCallTriggerHandlerTest {

    @TestSetup
    static void setupTestData() {
        // Create a test user to act as the call agent
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User testAgent = new User(
            FirstName = 'Test',
            LastName = 'Agent',
            Email = 'testagent@test.example.com',
            Username = 'testagent' + DateTime.now().getTime() + '@test.example.com',
            Alias = 'tagent',
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = p.Id
        );
        insert testAgent;
    }

    @IsTest
    static void testCompletedCallCreatesTask() {
        User agent = [SELECT Id FROM User WHERE LastName = 'Agent' AND FirstName = 'Test' LIMIT 1];

        VoiceCall vc = new VoiceCall(
            CallType = 'Inbound',
            CallDisposition = 'completed',
            FromPhoneNumber = '+15551234567',
            ToPhoneNumber = '+15559876543',
            CallDurationInSeconds = 120,
            CallStartDateTime = DateTime.now().addMinutes(-2),
            CallEndDateTime = DateTime.now(),
            UserId = agent.Id,
            VendorCallKey = 'TEST-' + DateTime.now().getTime()
        );

        Test.startTest();
        insert vc;
        Test.stopTest();

        List<Task> tasks = [
            SELECT Id, Subject, OwnerId, Priority
            FROM Task
            WHERE Subject LIKE 'Follow up:%'
            WITH USER_MODE
        ];

        Assert.isFalse(tasks.isEmpty(), 'A follow-up Task should be created for completed calls');
        Assert.areEqual(agent.Id, tasks[0].OwnerId, 'Task should be assigned to the call agent');
        Assert.isTrue(tasks[0].Subject.contains('+15551234567'), 'Task subject should contain caller phone number');
    }

    @IsTest
    static void testNonCompletedCallDoesNotCreateTask() {
        User agent = [SELECT Id FROM User WHERE LastName = 'Agent' AND FirstName = 'Test' LIMIT 1];

        VoiceCall vc = new VoiceCall(
            CallType = 'Inbound',
            CallDisposition = 'missed',
            FromPhoneNumber = '+15551234567',
            ToPhoneNumber = '+15559876543',
            CallDurationInSeconds = 0,
            CallStartDateTime = DateTime.now(),
            UserId = agent.Id,
            VendorCallKey = 'TEST-MISSED-' + DateTime.now().getTime()
        );

        Test.startTest();
        insert vc;
        Test.stopTest();

        List<Task> tasks = [
            SELECT Id FROM Task
            WHERE Subject LIKE 'Follow up:%'
            WITH USER_MODE
        ];

        Assert.isTrue(tasks.isEmpty(), 'No Task should be created for non-completed calls');
    }

    @IsTest
    static void testStatusTransitionToCompletedCreatesTask() {
        User agent = [SELECT Id FROM User WHERE LastName = 'Agent' AND FirstName = 'Test' LIMIT 1];

        VoiceCall vc = new VoiceCall(
            CallType = 'Outbound',
            CallDisposition = 'in-progress',
            FromPhoneNumber = '+15559876543',
            ToPhoneNumber = '+15551234567',
            CallDurationInSeconds = 0,
            CallStartDateTime = DateTime.now(),
            UserId = agent.Id,
            VendorCallKey = 'TEST-TRANSITION-' + DateTime.now().getTime()
        );
        insert vc;

        // Verify no task yet
        List<Task> tasksBefore = [
            SELECT Id FROM Task WHERE Subject LIKE 'Follow up:%' WITH USER_MODE
        ];
        Assert.isTrue(tasksBefore.isEmpty(), 'No Task should exist before call completes');

        // Transition to completed
        Test.startTest();
        vc.CallDisposition = 'completed';
        vc.CallEndDateTime = DateTime.now();
        vc.CallDurationInSeconds = 180;
        update vc;
        Test.stopTest();

        List<Task> tasksAfter = [
            SELECT Id, Subject FROM Task WHERE Subject LIKE 'Follow up:%' WITH USER_MODE
        ];

        Assert.isFalse(tasksAfter.isEmpty(), 'A Task should be created when call transitions to completed');
        Assert.isTrue(tasksAfter[0].Subject.contains('Outbound'), 'Task subject should reflect call type');
    }

    @IsTest
    static void testTranscriptAnalysisQueueable() {
        // Test the Queueable in isolation since ConversationEntry
        // records require actual telephony data
        Set<Id> fakeConversationIds = new Set<Id>();

        Test.startTest();
        VoiceCallTriggerHandler.TranscriptAnalysisQueueable job =
            new VoiceCallTriggerHandler.TranscriptAnalysisQueueable(fakeConversationIds);
        System.enqueueJob(job);
        Test.stopTest();

        // Verify no errors thrown with empty conversation IDs
        Assert.isTrue(true, 'Queueable should handle empty conversation sets gracefully');
    }

    @IsTest
    static void testBulkCompletedCalls() {
        User agent = [SELECT Id FROM User WHERE LastName = 'Agent' AND FirstName = 'Test' LIMIT 1];

        List<VoiceCall> calls = new List<VoiceCall>();
        for (Integer i = 0; i < 50; i++) {
            calls.add(new VoiceCall(
                CallType = 'Inbound',
                CallDisposition = 'completed',
                FromPhoneNumber = '+1555' + String.valueOf(1000000 + i),
                ToPhoneNumber = '+15559876543',
                CallDurationInSeconds = 60 + i,
                CallStartDateTime = DateTime.now().addMinutes(-5),
                CallEndDateTime = DateTime.now(),
                UserId = agent.Id,
                VendorCallKey = 'TEST-BULK-' + i + '-' + DateTime.now().getTime()
            ));
        }

        Test.startTest();
        insert calls;
        Test.stopTest();

        List<Task> tasks = [
            SELECT Id FROM Task WHERE Subject LIKE 'Follow up:%' WITH USER_MODE
        ];

        Assert.areEqual(50, tasks.size(), 'One Task should be created per completed call');
    }
}
