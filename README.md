# Nexus Ops — AI Customer Operations & Lead Intelligence Platform

> One inbox for every lead. One AI that never lets one slip.

An AI-powered lead intake, classification, and response system built with n8n, Groq, and Supabase. Demo configured for **HAPS Clinic** (cardiac screening services, Lahore).

## What It Does

- **WhatsApp intake** — receives inbound messages via webhook
- **Lead deduplication** — returning contacts are matched to their existing lead record
- **Conversation logging** — every message stored with full history
- **AI classification** — Groq classifies intent, urgency, and a 0–100 lead score
- **Audit trail** — every AI decision logged with the raw prompt and response
- **Grounded responses** — AI replies using only the clinic's service information
- **Lead Radar** — finds, vets and scores freelance/remote job leads from 11 sources every 4 hours (see below)

## Architecture

```
WhatsApp Webhook
    ↓
Workflow 1: WhatsApp Intake
    Validate → Normalize → Lead lookup → Insert/Update lead → Log conversation
    ↓
Workflow 4: AI Classification & Lead Scoring (Groq)
    Classify → Validate JSON → Log AI decision → Update lead
    ↓
Workflow 5: Response Generation (Groq)
    Generate grounded reply → Extract response
```

## Lead Radar (Workflow 7)

Finds work leads automatically instead of browsing job boards by hand.

```
Every 4 hours (cron)
    ↓
Fetch 11 sources in parallel
    Freelancer · RemoteOK · Jobicy · Himalayas · Working Nomads · Arbeitnow
    Hacker News · We Work Remotely · Reddit r/forhire · Remotive (3×/day only, to respect its rate limit)
    ↓
Normalize & Filter
    Weighted skill keywords · red-flag blocklist (unpaid, commission-only, pay-to-apply, "contact on Telegram")
    Freelancer.com: verified payment, client rating ≥ 4.0, ≤ 30 existing bids, minimum budget
    ↓
Save to Postgres — UNIQUE(source, external_id), so a post is never saved or scored twice
    ↓
Score with Groq — fit (0–100), client trust (high / medium / low), reason, suggested pitch
    ↓
Hot leads (score ≥ 80, trust not low) → Discord alert
```

**Design choices**

- **Trust before fit.** Low-trust posts are capped at 39/100, so an unverifiable or suspicious client can never trigger an alert, however well it matches. Unverified clients are capped at medium trust.
- **No invented claims.** The suggested pitch may only cite real portfolio projects. The model is told never to invent projects or client names.
- **Fails safe.** If the model's JSON can't be parsed, the lead is saved with score 0 and the reason, never silently dropped or falsely promoted.
- **Cheap to run.** Duplicates are filtered by the database before any LLM call, so each post is scored once.

Workflow: [`workflows/workflow-7-lead-radar.json`](./workflows/workflow-7-lead-radar.json) · Table: [`database/radar_leads.sql`](./database/radar_leads.sql)

## Screenshots

### Workflow 1 — WhatsApp Intake
![WhatsApp Intake](./screenshots/workflow-1-whatsapp-intake.png)

### Workflow 4 — AI Classification & Lead Scoring
![AI Classification](./screenshots/workflow-4-classification.png)

### Workflow 5 — Response Generation
![Response Generation](./screenshots/workflow-5-response.png)

### Workflow 6 — Human Approval Gate (roadmap)
![Approval Gate](./screenshots/workflow-6-approval-gate.png)

### Supabase — Conversations
![Conversations table](./screenshots/supabase-conversations.png)

### Supabase — AI Decisions (audit trail)
![AI decisions table](./screenshots/supabase-ai-decisions.png)

## Tech Stack

| Layer | Tool |
|---|---|
| Orchestration | n8n |
| LLM | Groq (`openai/gpt-oss-120b`) |
| Database | Supabase (PostgreSQL) |
| Embeddings (offline ingestion) | Ollama `nomic-embed-text` |
| Vector DB | Pinecone |

## Database Tables

- `leads` — one row per contact (intent, urgency, lead_score, status)
- `conversations` — every message, linked to its lead
- `ai_decisions` — audit log of every classification
- `radar_leads` — Lead Radar posts with score, fit, trust, reason and suggested pitch

Full schema: [`database/schema.sql`](./database/schema.sql)

## Current Status

**Working and tested end-to-end:**
- ✅ Workflow 1: WhatsApp intake + deduplication + logging
- ✅ Workflow 4: AI classification + audit trail
- ✅ Workflow 5: Grounded response generation
- ✅ Workflow 7: Lead Radar (scheduled every 4 hours, self-hosted n8n)

**Roadmap:**
- ⏳ Risk-based routing (high lead score → human approval)
- ⏳ Workflow 6: Human approval gate (built, not yet wired in)
- ⏳ Live vector retrieval from Pinecone in the response step
- ⏳ Sending replies back via Twilio WhatsApp
- ⏳ Email and web form intake
- ⏳ Error handler workflow

## Use Cases

Clinics, real estate agencies, service businesses, and any SMB receiving customer inquiries on WhatsApp.

## Contact

**Adnan** — AI Automation & Full-Stack Developer, Lahore
- GitHub: [Dar066](https://github.com/Dar066)
- Email: dar9435@gmail.com
- LinkedIn: [Muhammad Adnan Dar](https://www.linkedin.com/in/muhammad-adnan-dar-51951a141/)
