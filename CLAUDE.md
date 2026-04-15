# Conversation Intelligence Automation - Insurance Contact Center

## What This Is

This project contains working examples of **Salesforce Conversation Intelligence (CI) automation** for a Contact Center org. It demonstrates how to trigger Flows and Apex logic from voice calls and real-time conversation insights in Service Cloud Voice.

**Target Org:** Contact Center CCaaS (`admin223@sheridanccaas.demo`, alias `sfadmin-1775673354422`)
**Org ID:** `00DHp00000KNUxAMAX`
**Instance:** `storm-c71a80c215326b.my.salesforce.com`
**API Version:** 66.0

## The Problem We're Solving

Conversation Intelligence analyzes voice calls and generates insights (competitor mentions, escalation signals, keyword detections) — but the most valuable objects (`Insight`, `ConversationEntry`) do NOT support standard triggers or Record-Triggered Flows. This project shows the patterns that work around those limitations.

## Key Architecture Decision

**VoiceCall is the automation entry point.** It is the only core CI object with full trigger, Record-Triggered Flow, and Change Data Capture support. All automation should anchor on VoiceCall events, with deferred queries to Insight/ConversationEntry data.

## Object Support Matrix

| Object | Apex Trigger | Record-Triggered Flow | Change Data Capture | SOQL Queryable |
|--------|:---:|:---:|:---:|:---:|
| **VoiceCall** | Yes | Yes | Yes | Yes |
| **ConversationInsightEvent** | N/A (Platform Event) | Yes (PE-Triggered) | N/A | N/A |
| **CallCoachKeywordEvent** | N/A (Platform Event) | Yes (PE-Triggered) | N/A | N/A |
| **ConversationEntry** | No | No | No | Yes (read-only) |
| **Insight** | No | No | No | Yes (read-only) |
| **VoiceCoaching** | No | No | No | Yes |
| **Conversation** | Limited | Limited | No | Yes |

## What's In This Repo

### Flows (`force-app/main/default/flows/`)

1. **VoiceCall_Post_Call_Automation** — Record-Triggered Flow on VoiceCall
   - **Immediate path:** Fires when `CallDisposition = 'completed'`, creates a follow-up Task with call details, assigned to the handling agent
   - **Scheduled path (30 min):** Queries ConversationEntry records for the call's Conversation, checks if transcript data has been populated, flags lengthy conversations for review
   - This is the **primary recommended pattern** for most CI automation

2. **ConversationInsight_Event_Handler** — Platform Event-Triggered Flow on ConversationInsightEvent
   - Fires in **real-time** when Conversation Intelligence detects an insight during a live call
   - Routes on `InsightTypeName`: competitor mentions get high-priority alerts, escalation/complaint signals get escalation tasks, everything else gets a standard insight task
   - This is the **real-time alternative** — no polling, no scheduled delays

### Apex (`force-app/main/default/classes/` and `triggers/`)

3. **VoiceCallTrigger** + **VoiceCallTriggerHandler** — Apex trigger pattern
   - Fires on `after insert` and `after update` of VoiceCall
   - Detects status transition to `completed` (avoids re-firing on other updates)
   - Creates follow-up Tasks (bulkified)
   - Enqueues `TranscriptAnalysisQueueable` to asynchronously query ConversationEntry records
   - The Queueable groups entries by conversation and creates review tasks for lengthy calls

4. **VoiceCallTriggerHandlerTest** — Test class with 5 test methods
   - Completed call creates task
   - Non-completed call does not create task
   - Status transition detection
   - Queueable graceful handling
   - Bulk (50 records) verification

## Automation Patterns (Choose Your Approach)

### Pattern A: Record-Triggered Flow (Declarative — Recommended for Demos)
```
Call Ends --> VoiceCall.CallDisposition = 'completed'
         --> Flow fires immediately --> Create Task
         --> Scheduled Path (30 min) --> Query ConversationEntry --> Process transcript
```
**Use when:** You want a quick, demo-friendly, declarative approach. Easy to modify in Flow Builder.

### Pattern B: Platform Event Flow (Real-Time Insights)
```
Live Call --> Einstein detects keyword/competitor/escalation
         --> ConversationInsightEvent fires
         --> PE-Triggered Flow fires --> Route by InsightTypeName --> Create alert
```
**Use when:** You need real-time reaction to conversation signals during a live call. No delay.

### Pattern C: Apex Trigger + Queueable (Programmatic)
```
Call Ends --> VoiceCall trigger fires
         --> Immediate: Create Tasks (bulkified)
         --> Async: Enqueue TranscriptAnalysisQueueable
                    --> Query ConversationEntry
                    --> Analyze transcript
                    --> Create review tasks
```
**Use when:** You need complex logic, conditional branching, integration callouts, or custom keyword detection that Flow can't handle.

### Pattern D: Scheduled Polling (Batch/Scheduled Flow)
```
Every 15 min --> Query: SELECT FROM Insight WHERE CreatedDate = LAST_N_MINUTES:15
            --> Process new insights in bulk
```
**Use when:** You don't need real-time processing and want the simplest possible architecture.

## Key Platform Events Available

The org has three CI-related platform events, all with `Triggerable: true`:

### ConversationInsightEvent
Real-time insight detection. Key fields:
- `InsightTypeName` — e.g., "Competitor", "Escalation", "Pricing"
- `InsightTypeKey` — machine-readable insight identifier
- `InsightChannelType` — voice, chat, messaging
- `InsightKeywords` — JSON array of detected keywords
- `InsightParticipants` — JSON array of conversation participants
- `Detail` — human-readable insight description
- `InsightOwner` — the agent/owner of the conversation

### CallCoachKeywordEvent
Keyword detection for call coaching. Key fields:
- `Content` — JSON payload with keyword match details
- `Operation` — the type of keyword operation detected

### VoiceCallResumeFlowEvent
Used to resume a paused Flow during a voice call. Key fields:
- `CorrelationIdentifier` — links back to the paused flow interview
- `EventPayload` — JSON with resume context

## Org Data Profile

As of 2026-04-15:
- **33 VoiceCall records** — all Inbound, all completed, durations 18-251 seconds
- **0 ConversationEntry records** — transcript data may require call recording processing
- **0 existing Flows** — clean slate for automation
- Calls route to `+17044131760` from various caller numbers
- All calls have associated `ConversationId` values

## How to Deploy

```bash
# Deploy everything to the Contact Center org
sf project deploy start --source-dir force-app -o admin223@sheridanccaas.demo

# Deploy only the Flows
sf project deploy start --source-dir force-app/main/default/flows -o admin223@sheridanccaas.demo

# Deploy only the Apex
sf project deploy start --source-dir force-app/main/default/classes -o admin223@sheridanccaas.demo
sf project deploy start --source-dir force-app/main/default/triggers -o admin223@sheridanccaas.demo

# Run tests after deployment
sf apex run test --class-names VoiceCallTriggerHandlerTest -o admin223@sheridanccaas.demo --wait 10
```

**Important:** After deploying Flows, activate them in Setup > Flows. They deploy in `Draft` status.

## How to Extend

### Add a new insight type handler
1. Open `ConversationInsight_Event_Handler` flow in Flow Builder
2. Add a new outcome to the `decision_Insight_Type` decision element
3. Add a condition matching on `$Record.InsightTypeName`
4. Connect it to a new action (Create Task, Send Email, Post to Slack, etc.)

### Add keyword detection in Apex
Extend `TranscriptAnalysisQueueable.execute()`:
```apex
// In the loop over conversation entries:
for (ConversationEntry entry : convEntries) {
    String msg = entry.Message?.toLowerCase();
    if (msg != null && (msg.contains('cancel') || msg.contains('competitor'))) {
        // Create high-priority alert task
    }
}
```

### Add a custom platform event bridge
If you need to trigger external systems:
```apex
// In VoiceCallTriggerHandler.handleAfterUpdate():
List<Call_Completed__e> events = new List<Call_Completed__e>();
for (VoiceCall vc : newlyCompletedCalls) {
    events.add(new Call_Completed__e(
        VoiceCallId__c = vc.Id,
        CallerPhone__c = vc.FromPhoneNumber,
        Duration__c = vc.CallDurationInSeconds
    ));
}
EventBus.publish(events);
```

### Query insights on a schedule
```apex
// In a Schedulable class:
List<Insight> recentInsights = [
    SELECT Id, InsightType, ActualText, RelatedRecordId, CreatedDate
    FROM Insight
    WHERE CreatedDate = LAST_N_MINUTES:15
    WITH USER_MODE
];
```

## Common SOQL Queries

```sql
-- Recent completed calls with conversation IDs
SELECT Id, CallType, CallDisposition, CallDurationInSeconds,
       FromPhoneNumber, ToPhoneNumber, ConversationId, UserId
FROM VoiceCall
WHERE CallDisposition = 'completed'
ORDER BY CallEndDateTime DESC
LIMIT 10

-- Conversation transcript entries for a specific call
SELECT Id, Message, ActorName, ActorType, EntryTime
FROM ConversationEntry
WHERE ConversationId = '0dwXXXXXXXXXXXXXXX'
ORDER BY EntryTime ASC

-- Voice coaching records
SELECT Id, TraineeId, RelatedRecordId, CreatedDate
FROM VoiceCoaching
ORDER BY CreatedDate DESC
```

## Gotchas and Limitations

1. **Insight records are created asynchronously** — can take 5 min to hours after a call ends. Never query them in a synchronous trigger context expecting immediate results.

2. **ConversationEntry is NOT triggerable** — you must poll or use the scheduled path pattern.

3. **Insight records are read-only** — queryable via SOQL, but you cannot create/update/delete them via DML.

4. **ConversationEntry volume is high** — a 30-minute call can produce hundreds of entries. Watch governor limits.

5. **ConversationInsightEvent fires during live calls** — not after. If you need post-call analysis, use VoiceCall triggers with scheduled paths.

6. **VoiceCall.CallDisposition vs CallStatus** — `CallDisposition` is the field that reliably indicates call completion (`'completed'`). `CallStatus` is an internal status field (`'COMPLETED'`). The flows and triggers in this repo use `CallDisposition`.

7. **Editions matter** — Full CI with keyword detection requires Sales Cloud Einstein or Revenue Intelligence licenses. Service Cloud Voice alone provides VoiceCall + transcription but may not include the full Insight generation engine.

8. **Flows deploy as Draft** — you must manually activate them in Setup after deployment.
