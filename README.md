# Conversation Intelligence Automation for Service Cloud Voice

Starter kit for automating post-call and real-time conversation intelligence workflows in a Salesforce Contact Center org using Service Cloud Voice.

## The Problem

Salesforce Conversation Intelligence (CI) analyzes voice calls and detects insights like competitor mentions, escalation signals, and keyword matches. But the objects that hold this data — `Insight` and `ConversationEntry` — **do not support triggers or Record-Triggered Flows**. This repo provides the patterns that work around those limitations so you can build automation on top of CI.

## Prerequisites

Before you start, you need:

1. **Salesforce CLI (sf)** installed — [Install guide](https://developer.salesforce.com/tools/salesforcecli)
2. **A Contact Center org** with Service Cloud Voice enabled and Conversation Intelligence configured
3. **SF CLI authenticated** to the target org:
   ```bash
   sf org login web -a my-contact-center
   ```
4. **Claude Code** installed (for extending the examples using the CLAUDE.md context):
   ```bash
   npm install -g @anthropic-ai/claude-code
   ```

## Quick Start

### 1. Clone the repo

```bash
git clone https://github.com/brendansheridan/demoinbox.git
cd demoinbox
```

### 2. Update the target org

Open `sfdx-project.json` and confirm the `sourceApiVersion` matches your org. Then authenticate:

```bash
sf org login web -a my-contact-center
```

### 3. Deploy to your org

```bash
# Deploy everything
sf project deploy start --source-dir force-app -o my-contact-center

# Or deploy individually
sf project deploy start --source-dir force-app/main/default/flows -o my-contact-center
sf project deploy start --source-dir force-app/main/default/classes -o my-contact-center
sf project deploy start --source-dir force-app/main/default/triggers -o my-contact-center
```

### 4. Activate the Flows

Flows deploy as **Draft**. You must activate them manually:

1. Go to **Setup > Flows**
2. Find **VoiceCall Post Call Automation** and click **Activate**
3. Find **Conversation Insight Event Handler** and click **Activate**

> **Important:** Don't activate both the Flow and the Apex trigger at the same time — they do similar things. Pick one approach per use case to avoid duplicate Tasks.

### 5. Run tests

```bash
sf apex run test --class-names VoiceCallTriggerHandlerTest -o my-contact-center --wait 10
```

## What's Included

### Two Flow-Based Patterns

| Flow | Trigger | When It Fires | What It Does |
|------|---------|---------------|--------------|
| **VoiceCall Post Call Automation** | Record-Triggered (VoiceCall) | When `CallDisposition = 'completed'` | Creates a follow-up Task immediately, then queries ConversationEntry records after 30 minutes via a scheduled path |
| **Conversation Insight Event Handler** | Platform Event (ConversationInsightEvent) | Real-time during a live call when Einstein detects an insight | Routes by insight type — competitor mentions, escalations, and general insights each create different priority Tasks |

### One Apex-Based Pattern

| Component | Purpose |
|-----------|---------|
| **VoiceCallTrigger** | Entry point — fires on `after insert` and `after update` of VoiceCall |
| **VoiceCallTriggerHandler** | Logic layer — detects completion transitions, creates Tasks, enqueues async transcript analysis |
| **VoiceCallTriggerHandlerTest** | 5 test methods covering happy path, edge cases, and bulk (50 records) |

## Which Pattern Should I Use?

| Scenario | Pattern | Why |
|----------|---------|-----|
| Demo or POC | **VoiceCall Record-Triggered Flow** | Declarative, easy to modify in Flow Builder, visible in Setup |
| Real-time alerts during live calls | **ConversationInsightEvent Flow** | Fires immediately when Einstein detects keywords — no delay |
| Complex post-call logic, callouts, keyword scanning | **Apex Trigger + Queueable** | Full programmatic control, async transcript processing |
| Batch insight processing | **Scheduled Flow or Batch Apex** (not included, see CLAUDE.md for pattern) | Simplest architecture for non-real-time needs |

## How It Works

### Post-Call Automation (VoiceCall trigger)

```
Agent completes a call
        |
        v
VoiceCall.CallDisposition = 'completed'
        |
        v
  +-----+-----+
  |             |
  v             v
IMMEDIATE    SCHEDULED (30 min)
  |             |
  v             v
Create        Query ConversationEntry
follow-up     for transcript data
Task             |
              v
           Flag lengthy
           conversations
           for review
```

### Real-Time Insight Handling (Platform Event)

```
Live call in progress
        |
        v
Einstein detects keyword/competitor/escalation
        |
        v
ConversationInsightEvent published
        |
        v
  +-----+-----+-----+
  |           |       |
  v           v       v
Competitor  Escalation  Other
  |           |         |
  v           v         v
HIGH        HIGH      Normal
priority    priority  priority
alert       alert     task
```

## Extending the Examples

The fastest way to extend this project is with Claude Code. The `CLAUDE.md` file contains the full architecture context — object support matrix, platform event schemas, SOQL queries, and extension patterns. Just run:

```bash
claude
```

Claude Code will pick up the `CLAUDE.md` automatically and understand the CI architecture, what objects are triggerable, and how to build on the existing patterns.

### Common Extensions

**Add a new insight type handler:**
Open `ConversationInsight_Event_Handler` in Flow Builder, add a new outcome to the decision element matching on `InsightTypeName`, and wire it to your action.

**Add keyword detection in Apex:**
Extend `TranscriptAnalysisQueueable.execute()` in `VoiceCallTriggerHandler.cls` to scan `ConversationEntry.Message` for specific terms and create alerts.

**Add a custom platform event for external systems:**
Create a custom platform event (e.g., `Call_Completed__e`) and publish it from `VoiceCallTriggerHandler.handleAfterUpdate()` so downstream systems can subscribe.

**Add scheduled insight polling:**
Create a Scheduled Flow or Schedulable Apex class that queries `Insight WHERE CreatedDate = LAST_N_MINUTES:15` and processes new insights in bulk.

## Key Object Constraints

This is the most important thing to understand when building CI automation:

| Object | Can Trigger? | Can Flow Trigger? | Can Query? |
|--------|:---:|:---:|:---:|
| **VoiceCall** | Yes | Yes | Yes |
| **ConversationInsightEvent** | Platform Event | Yes | N/A |
| **CallCoachKeywordEvent** | Platform Event | Yes | N/A |
| **ConversationEntry** | **No** | **No** | Yes (read-only) |
| **Insight** | **No** | **No** | Yes (read-only) |

**Bottom line:** VoiceCall is your automation anchor. ConversationInsightEvent is your real-time hook. Everything else requires polling or deferred queries.

## Gotchas

- **Insight records arrive late.** Einstein processes call recordings asynchronously — insights can take 5 minutes to hours to appear. The 30-minute scheduled path in the VoiceCall flow accounts for this.
- **ConversationEntry volume is high.** A 30-minute call can produce hundreds of entries. Watch governor limits when querying.
- **Don't run both patterns simultaneously.** If you activate the VoiceCall Flow AND the Apex trigger, you'll get duplicate Tasks. Pick one.
- **Flows deploy as Draft.** Always activate them in Setup after deployment.
- **Editions matter.** Full CI keyword detection requires Sales Cloud Einstein or Revenue Intelligence licenses. Service Cloud Voice alone gives you VoiceCall + transcription but may not generate Insight records.
