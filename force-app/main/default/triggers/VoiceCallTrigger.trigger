/**
 * VoiceCallTrigger
 *
 * Fires on VoiceCall create/update. Delegates to VoiceCallTriggerHandler
 * for post-call automation: Task creation, conversation entry analysis,
 * and custom platform event publishing.
 *
 * Target Org: Contact Center (admin223@sheridanccaas.demo)
 */
trigger VoiceCallTrigger on VoiceCall (after insert, after update) {
    VoiceCallTriggerHandler handler = new VoiceCallTriggerHandler();

    if (Trigger.isAfter && Trigger.isInsert) {
        handler.handleAfterInsert(Trigger.new);
    }

    if (Trigger.isAfter && Trigger.isUpdate) {
        handler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
