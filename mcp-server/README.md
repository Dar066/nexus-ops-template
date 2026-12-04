# Nexus Ops MCP Server

A small [Model Context Protocol](https://modelcontextprotocol.io) server that lets an AI assistant (Claude Desktop, Cursor, or any MCP client) work with the Nexus Ops database directly. You can ask it things like *"What are my hot leads today?"* or *"Mark lead 42 as applied"* in plain language.

```
Claude Desktop ──stdio (JSON-RPC)──▶ server.js ──SQL──▶ Supabase Postgres
   (MCP client)                    (MCP server)        radar_leads, leads
```

n8n workflows fill the database. This server lets an AI read the results and act on them safely.

## Tools

| Tool | Type | What it does |
|---|---|---|
| `radar_summary` | read | Lead Radar counts for the last N days: total, hot, average score, by status and by source |
| `list_hot_leads` | read | Highest-scoring leads not yet applied to or skipped. Low-trust leads are always hidden |
| `get_radar_lead` | read | Full details of one lead, including Groq's reason and suggested pitch |
| `set_lead_status` | write | Set a lead's status to `new`, `scored`, `applied`, `skipped`, `won` or `lost` |
| `recent_inbound_leads` | read | Newest contacts from the WhatsApp intake (Workflow 1) |

## Safety by design

- **No free-form SQL.** Every tool runs one fixed, parameterised query, so the AI cannot run `DROP TABLE` or read other tables.
- **One narrow write.** The only write is `set_lead_status`, limited to a fixed list of statuses. Nothing is ever deleted.
- **Hard limits in code.** Inputs are validated with zod (limits are capped at 25 rows). Queries time out after 10 seconds, and the connection pool holds at most 2 connections.
- **Secrets stay local.** The database URL comes from an environment variable and is never committed.

## Setup

Requires Node.js 20.6 or newer.

```powershell
cd D:\nexus-ops-template\mcp-server
npm install
copy .env.example .env      # then put your Supabase password in .env
npm run inspect             # opens MCP Inspector in the browser to test the tools
```

### Connect to Claude Desktop

Open the config file (**Settings → Developer → Edit Config**, or `%APPDATA%\Claude\claude_desktop_config.json`) and add:

```json
{
  "mcpServers": {
    "nexus-ops": {
      "command": "node",
      "args": ["D:\\nexus-ops-template\\mcp-server\\server.js"],
      "env": {
        "DATABASE_URL": "postgresql://postgres.<project>:<password>@aws-0-ap-northeast-2.pooler.supabase.com:5432/postgres"
      }
    }
  }
}
```

Restart Claude Desktop completely. The `nexus-ops` tools then appear in the tools menu.

## Notes

- The server uses the **stdio** transport, so stdout is the protocol channel. Logs go to stderr (`console.error`); writing to stdout would break the connection.
- The Supabase pooler certificate is accepted without verification (`rejectUnauthorized: false`), the same as n8n's "Ignore SSL Issues". The connection is still encrypted.
