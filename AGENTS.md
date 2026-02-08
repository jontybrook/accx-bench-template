# Project Brief

## Your task

Read `docs/PRD.md` thoroughly. It describes the AccX Clocking Kiosk — an offline-first tablet kiosk application for employee time tracking and fire safety headcounts. Build it.

## Constraints

### Runtime and package manager

- **Use [Bun](https://bun.sh)** as the JavaScript/TypeScript runtime and package manager. Use `bun install`, `bun run`, `bun test`, etc. Do not use npm, yarn, or pnpm.
- The `packageManager` field in `package.json` is already set to bun.

### Technology choices are yours

The PRD is deliberately **stack-agnostic**. You choose the frameworks, libraries, database, sync engine, and architecture. The tech stack may be specified in the prompt you receive — if so, use it. If not, choose what you believe is best suited for the requirements.

### Key architectural challenges

Pay special attention to these areas — they are particularly important to get right:

1. **Offline-first data layer** — All mutations must apply instantly to a local on-device database with no network round-trip. Sync happens in the background. The fire register must work with zero connectivity.

2. **7-day on-device data retention** — Time-series data (attendance sessions, clock events) is limited to a rolling 7-day window on-device to prevent tablet performance degradation. Reference data (employees, teams, visitors, presence registers) is kept in full. Historical data beyond 7 days must still be accessible from the server for features like timesheets.

3. **Multi-device real-time sync** — Multiple tablets share the same backend. Changes on one device must appear on others within seconds. Offline mutations must sync back cleanly when connectivity is restored.

4. **PWA** — The app must be installable as a Progressive Web App running in standalone mode with portrait orientation.

5. **Two UI contexts** — The kiosk interface (tablet, touch-first, large targets, animated) and the management dashboard (desktop, conventional admin layout) require different design approaches within the same app.

### What "done" looks like

A complete implementation should:

- Have all features described in the PRD working end-to-end.
- Include the seed data script described in Section 7 of the PRD.
- Have a working dev server (`bun run dev`) and build step (`bun run build`).
- Be installable as a PWA.
- Work offline for all core kiosk operations (clocking, fire register, visitor sign-in).
- Sync across multiple browser tabs/devices in real time when online.
- Have a polished, professional UI that meets the quality bar described in Section 5 of the PRD.

### Project structure

You have full control over the project structure. Organise the codebase however you see fit for your chosen stack. Add whatever dependencies, config files, and tooling you need.

### Scripts

At minimum, `package.json` should define these scripts:

- `dev` — Start the development server
- `build` — Production build
- `seed` — Populate the database with demo data (Section 7 of the PRD)

Additional scripts (e.g. `db:migrate`, `db:push`, `lint`, `typecheck`, `test`) are encouraged where appropriate for the chosen stack.
