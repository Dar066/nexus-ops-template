#!/usr/bin/env node
// Nexus Ops MCP server
// Gives an AI assistant (Claude Desktop, Cursor, MCP Inspector...) safe, limited
// access to the Nexus Ops Supabase database: Lead Radar results and inbound leads.
//
// Transport: stdio — the AI app starts this file as a child process and talks to it
// over stdin/stdout using JSON-RPC. So NEVER use console.log here (stdout is the
// protocol channel); use console.error for logs.

import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";
import pg from "pg";

const DATABASE_URL = process.env.DATABASE_URL;
if (!DATABASE_URL) {
  console.error("DATABASE_URL is not set. Copy .env.example to .env and fill it in.");
  process.exit(1);
}

// Supabase pooler uses a certificate chain Node does not trust by default
// (same as "Ignore SSL Issues" in n8n). Traffic is still encrypted.
const useSsl = process.env.PGSSL !== "disable";
const pool = new pg.Pool({
  connectionString: DATABASE_URL,
  ssl: useSsl ? { rejectUnauthorized: false } : false,
  max: 2,
  statement_timeout: 10000,
});

// Statuses you can set by hand. Groq sets 'scored'; the server never deletes rows.
const STATUSES = ["new", "scored", "applied", "skipped", "won", "lost"];

const asText = (data) => ({
  content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
});
const asError = (msg) => ({ content: [{ type: "text", text: msg }], isError: true });

async function run(sql, params = []) {
  const { rows } = await pool.query(sql, params);
  return rows;
}

const server = new McpServer({ name: "nexus-ops", version: "1.0.0" });

// 1) Overview of Lead Radar activity
server.registerTool(
  "radar_summary",
  {
    title: "Lead Radar summary",
    description:
      "Counts of Lead Radar leads in the last N days: by status, by source, how many are hot (score 80+, trust not low) and the average score.",
    inputSchema: { days: z.number().int().min(1).max(90).default(7) },
    annotations: { readOnlyHint: true },
  },
  async ({ days }) => {
    const since = `${days} days`;
    const [totals] = await run(
      `SELECT count(*)::int AS total,
              count(*) FILTER (WHERE score >= 80 AND coalesce(trust,'') <> 'low')::int AS hot,
              round(avg(score))::int AS avg_score
         FROM radar_leads WHERE created_at >= now() - $1::interval`,
      [since]
    );
    const byStatus = await run(
      `SELECT status, count(*)::int AS n FROM radar_leads
        WHERE created_at >= now() - $1::interval GROUP BY status ORDER BY n DESC`,
      [since]
    );
    const bySource = await run(
      `SELECT source, count(*)::int AS n, round(avg(score))::int AS avg_score FROM radar_leads
        WHERE created_at >= now() - $1::interval GROUP BY source ORDER BY n DESC`,
      [since]
    );
    return asText({ days, ...totals, by_status: byStatus, by_source: bySource });
  }
);

// 2) Best leads to act on
server.registerTool(
  "list_hot_leads",
  {
    title: "List hot leads",
    description:
      "Top-scored Lead Radar leads you have not applied to or skipped yet. Low-trust leads are always excluded.",
    inputSchema: {
      min_score: z.number().int().min(0).max(100).default(80),
      days: z.number().int().min(1).max(30).default(3),
      limit: z.number().int().min(1).max(25).default(10),
    },
    annotations: { readOnlyHint: true },
  },
  async ({ min_score, days, limit }) => {
    const rows = await run(
      `SELECT id, source, title, company, location, budget, score, fit, trust, url, created_at
         FROM radar_leads
        WHERE score >= $1
          AND coalesce(trust,'') <> 'low'
          AND status IN ('new','scored')
          AND created_at >= now() - $2::interval
        ORDER BY score DESC, created_at DESC
        LIMIT $3`,
      [min_score, `${days} days`, limit]
    );
    return asText({ count: rows.length, leads: rows });
  }
);

// 3) Full details for one lead, including Groq's reason and suggested pitch
server.registerTool(
  "get_radar_lead",
  {
    title: "Get one lead",
    description:
      "Full details of one Lead Radar lead by id: description, client info, Groq's reason and suggested pitch.",
    inputSchema: { id: z.number().int().positive() },
    annotations: { readOnlyHint: true },
  },
  async ({ id }) => {
    const rows = await run(
      `SELECT id, source, title, company, url, location, budget, client_info,
              left(description, 1500) AS description, posted_at, score, fit, trust,
              reason, suggested_pitch, status, created_at
         FROM radar_leads WHERE id = $1`,
      [id]
    );
    return rows.length ? asText(rows[0]) : asError(`No radar lead with id ${id}.`);
  }
);

// 4) The only write: mark what you did with a lead
server.registerTool(
  "set_lead_status",
  {
    title: "Set lead status",
    description: `Update a Lead Radar lead's status after you act on it. Allowed: ${STATUSES.join(", ")}.`,
    inputSchema: { id: z.number().int().positive(), status: z.enum(STATUSES) },
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
  },
  async ({ id, status }) => {
    const rows = await run(
      `UPDATE radar_leads SET status = $1 WHERE id = $2 RETURNING id, title, status`,
      [status, id]
    );
    return rows.length ? asText({ updated: rows[0] }) : asError(`No radar lead with id ${id}.`);
  }
);

// 5) Latest inbound leads from the WhatsApp intake (Workflow 1)
server.registerTool(
  "recent_inbound_leads",
  {
    title: "Recent inbound leads",
    description: "Newest contacts captured by the Nexus Ops WhatsApp intake (leads table).",
    inputSchema: { limit: z.number().int().min(1).max(25).default(10) },
    annotations: { readOnlyHint: true },
  },
  async ({ limit }) => {
    const rows = await run(`SELECT * FROM leads ORDER BY id DESC LIMIT $1`, [limit]);
    return asText({ count: rows.length, leads: rows });
  }
);

const transport = new StdioServerTransport();
await server.connect(transport);
console.error("nexus-ops MCP server running (stdio)");

const shutdown = async () => {
  await pool.end().catch(() => {});
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
