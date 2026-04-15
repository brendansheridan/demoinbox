/**
 * VoiceCallTriggerHandler
 *
 * Handles VoiceCall trigger events for post-call automation in the
 * Contact Center org. Demonstrates two patterns:
 *
 * 1. Immediate: Create follow-up Tasks when calls complete
 * 2. Deferred: Query ConversationEntry records for transcript analysis
 *
 * Key objects in play:
 * - VoiceCall: the call record (triggerable, queryable)
 * - ConversationEntry: transcript lines (queryable only, NOT triggerable)
 * - ConversationInsightEvent: platform event for real-time insights
 *
 * Target Org: Contact Center (admin223@sheridanccaas.demo)
 */
public with sharing class VoiceCallTriggerHandler {

    private static final String STATUS_COMPLETED = 'completed';

    /**
     * After Insert: handle newly created VoiceCall records.
     * Calls arrive here when a new call is logged in the system.
     */
    public void handleAfterInsert(List<VoiceCall> newCalls) {
        List<VoiceCall> completedCalls = filterCompletedCalls(newCalls);
        if (!completedCalls.isEmpty()) {
            createFollowUpTasks(completedCalls);
        }
    }

    /**
     * After Update: handle VoiceCall status transitions.
     * Primary use case: call moves to COMPLETED disposition.
     */
    public void handleAfterUpdate(List<VoiceCall> newCalls, Map<Id, VoiceCall> oldMap) {
        List<VoiceCall> newlyCompletedCalls = new List<VoiceCall>();

        for (VoiceCall vc : newCalls) {
            VoiceCall oldVc = oldMap.get(vc.Id);
            Boolean justCompleted = vc.CallDisposition == STATUS_COMPLETED
                && oldVc.CallDisposition != STATUS_COMPLETED;

            if (justCompleted) {
                newlyCompletedCalls.add(vc);
            }
        }

        if (!newlyCompletedCalls.isEmpty()) {
            createFollowUpTasks(newlyCompletedCalls);
            enqueueTranscriptAnalysis(newlyCompletedCalls);
        }
    }

    /**
     * Creates a follow-up Task for each completed call, assigned to the
     * agent who handled the call.
     */
    private void createFollowUpTasks(List<VoiceCall> completedCalls) {
        List<Task> tasks = new List<Task>();

        for (VoiceCall vc : completedCalls) {
            Task t = new Task(
                Subject = buildTaskSubject(vc),
                Description = buildTaskDescription(vc),
                OwnerId = vc.UserId,
                WhatId = vc.RelatedRecordId,
                ActivityDate = Date.today().addDays(1),
                Priority = 'Normal',
                Status = 'Not Started'
            );
            tasks.add(t);
        }

        if (!tasks.isEmpty()) {
            insert as user tasks;
        }
    }

    /**
     * Enqueues a Queueable job to query ConversationEntry records after
     * a delay. ConversationEntry records are populated asynchronously by
     * the telephony platform, so immediate queries may return empty results.
     */
    private void enqueueTranscriptAnalysis(List<VoiceCall> completedCalls) {
        Set<Id> conversationIds = new Set<Id>();
        for (VoiceCall vc : completedCalls) {
            if (vc.ConversationId != null) {
                conversationIds.add(vc.ConversationId);
            }
        }

        if (!conversationIds.isEmpty()) {
            System.enqueueJob(new TranscriptAnalysisQueueable(conversationIds));
        }
    }

    /**
     * Filters a list of VoiceCall records to only those with completed disposition.
     */
    private List<VoiceCall> filterCompletedCalls(List<VoiceCall> calls) {
        List<VoiceCall> completed = new List<VoiceCall>();
        for (VoiceCall vc : calls) {
            if (vc.CallDisposition == STATUS_COMPLETED) {
                completed.add(vc);
            }
        }
        return completed;
    }

    private String buildTaskSubject(VoiceCall vc) {
        return 'Follow up: ' + vc.CallType + ' call from ' + vc.FromPhoneNumber
            + ' (' + vc.CallDurationInSeconds + 's)';
    }

    private String buildTaskDescription(VoiceCall vc) {
        return 'Auto-generated follow-up from Voice Call.\n'
            + 'Call Type: ' + vc.CallType + '\n'
            + 'From: ' + vc.FromPhoneNumber + '\n'
            + 'To: ' + vc.ToPhoneNumber + '\n'
            + 'Duration: ' + vc.CallDurationInSeconds + ' seconds\n'
            + 'Disposition: ' + vc.CallDisposition + '\n'
            + 'Voice Call ID: ' + vc.Id;
    }

    /**
     * Queueable job that queries ConversationEntry records for completed calls.
     * Runs asynchronously to give the telephony platform time to populate
     * transcript data.
     *
     * Extend this class to add keyword detection, sentiment scoring,
     * or integration with external analytics systems.
     */
    public class TranscriptAnalysisQueueable implements Queueable {
        private Set<Id> conversationIds;

        public TranscriptAnalysisQueueable(Set<Id> conversationIds) {
            this.conversationIds = conversationIds;
        }

        public void execute(QueueableContext context) {
            List<ConversationEntry> entries = [
                SELECT Id, ConversationId, Message, ActorName, ActorType, EntryTime
                FROM ConversationEntry
                WHERE ConversationId IN :conversationIds
                WITH USER_MODE
                ORDER BY EntryTime ASC
            ];

            if (entries.isEmpty()) {
                return;
            }

            // Group entries by conversation for processing
            Map<Id, List<ConversationEntry>> entriesByConversation = new Map<Id, List<ConversationEntry>>();
            for (ConversationEntry entry : entries) {
                if (!entriesByConversation.containsKey(entry.ConversationId)) {
                    entriesByConversation.put(entry.ConversationId, new List<ConversationEntry>());
                }
                entriesByConversation.get(entry.ConversationId).add(entry);
            }

            // Example: create a summary Task for conversations with many entries
            List<Task> summaryTasks = new List<Task>();
            for (Id convId : entriesByConversation.keySet()) {
                List<ConversationEntry> convEntries = entriesByConversation.get(convId);
                if (convEntries.size() > 10) {
                    Task t = new Task(
                        Subject = 'Review lengthy conversation (' + convEntries.size() + ' entries)',
                        Description = 'This conversation had ' + convEntries.size()
                            + ' entries and may require manager review.\n'
                            + 'Conversation ID: ' + convId,
                        Priority = 'High',
                        Status = 'Not Started',
                        ActivityDate = Date.today()
                    );
                    summaryTasks.add(t);
                }
            }

            if (!summaryTasks.isEmpty()) {
                insert as user summaryTasks;
            }
        }
    }
}
