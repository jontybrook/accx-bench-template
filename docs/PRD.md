# AccX Kiosk — Product Requirements Document (v2)

## 1. Overview

AccX is a **tablet-mounted kiosk application** used at office entry/exit points. Employees clock in and out using a 6-digit PIN as they enter and leave the building. The app runs on tablets positioned by doors — typically one per entrance.

The application serves two primary purposes:

1. **Time tracking** — record employee working hours (including breaks), and generate weekly timesheets grouped by team/department.
2. **Fire safety** — in a fire or fire drill, the tablet is unplugged and carried by a fire warden to the evacuation meeting point. The warden activates the Fire Register to take a headcount of everyone who was clocked in.

### Physical environment

- Single office site with approximately 100 employees.
- 2 tablets mounted by 2 entrance doors.
- Both tablets must share real-time state — a clock-in on one tablet must appear on the other within seconds.
- The app must be installable as a PWA running in `standalone` mode with `portrait` orientation.

### Why offline-first matters

During a fire evacuation the tablet is physically unplugged from power and carried outside. It loses Wi-Fi as the warden walks to the car park. **The app must continue working with zero network connectivity.** All employee and recent attendance data must be replicated to the device's local storage ahead of time so the fire register works entirely offline. When the tablet reconnects, any changes made offline (e.g. presence check updates, new clock events) must sync back to the server automatically.

---

## 2. Concepts and entities

The application revolves around seven core concepts. The data model, schema design, ID scheme, indexing strategy, and storage technology are left entirely to the implementor — what follows describes the logical entities, their relationships, and the information each must capture.

### 2.1 Employees

An employee is a person who works at the office and uses the kiosk to clock in and out.

- Has a first name, last name, and email address.
- Has a unique 6-digit PIN used for authentication at the kiosk. PINs must be unique across all employees within a deployment.
- Belongs to zero or one team.
- Has one or more roles: `EMPLOYEE`, `MANAGER`, or `SUPER_ADMIN`. Roles control access to the management dashboard (managers and super admins only).
- Is scoped to a tenant (see Section 3).

### 2.2 Teams

A team (or department) is an organisational grouping of employees.

- Has a name (e.g. "Operations", "Platform", "Support").
- Employees are optionally assigned to a team.
- Teams are used to group employees visually on the fire register and in management views.
- Is scoped to a tenant.

### 2.3 Attendance sessions

An attendance session represents a single continuous period of work — typically one day, from when an employee clocks in until they clock out at the end of the day.

- Belongs to one employee.
- Tracks the total hours worked (calculated from clock events).
- Has a completion status — open (employee is still on shift) or complete (employee has clocked out for the day).
- When complete, records whether the employee was clocked out by themselves or automatically by the system (see auto clock-out, Section 4.7).
- Is scoped to a tenant.

### 2.4 Clock events

A clock event records a single transition within an attendance session. Events form an ordered timeline that determines the employee's current status and total hours worked.

There are three meaningful event types:

| Event                    | Meaning                                    |
|--------------------------|--------------------------------------------|
| Clock in (for work)      | Employee starts or resumes working         |
| Clock out (for work)     | Employee ends their day                    |
| Clock out (for break)    | Employee goes off premises temporarily     |

The current status of an employee is always determined by the most recent event in their latest open attendance session:
- After a "clock in for work" event → the employee is **clocked in**.
- After a "clock out for break" event → the employee is **on break** (off premises but still on shift).
- After a "clock out for work" event, or if they have no open session → the employee is **not clocked in**.

Clock events may optionally carry a location string (e.g. "Entrance") and are scoped to a tenant.

### 2.5 Visitors

A visitor is a non-employee who is on-site temporarily and needs to be tracked for fire safety purposes.

- Has a first name, last name, and company name.
- Has a sign-in/sign-out status with corresponding timestamps.
- Visitors who are currently signed in are included in fire registers.
- Is scoped to a tenant.

### 2.6 Presence registers (fire registers)

A presence register is a point-in-time headcount snapshot, primarily used during fire drills or evacuations. It can also be used for ad-hoc headcounts (e.g. during a meeting or event).

- Records when it was created.
- Has an optional free-text notes field for the fire warden.
- Has a finalised/active status. Once finalised, the register is locked and becomes a read-only compliance record. The finalisation timestamp is recorded.
- Optionally carries a reason (e.g. "fire drill", "site visit").
- Is scoped to a tenant.

### 2.7 Presence checks

A presence check is a single entry within a presence register — one per person (employee or visitor).

- Links to exactly one presence register.
- Links to either an employee or a visitor (never both).
- Records whether the person has been confirmed as present by the fire warden.
- For employees: captures a snapshot of their clocking status at the time the register was created (clocked in, on break, or clocked out), their team at that moment, and the timestamp of their most recent clock event.
- Is scoped to a tenant.

### 2.8 Relationships summary

```
Team ←── Employee (many-to-one, optional)
Employee ←── Attendance Session (one-to-many)
Attendance Session ←── Clock Event (one-to-many, ordered by time)
Presence Register ←── Presence Check (one-to-many)
Presence Check ──→ Employee (many-to-one, for employee checks)
Presence Check ──→ Visitor (many-to-one, for visitor checks)
```

---

## 3. Tenancy model

The application is single-tenant for a given deployment, but the design should make it straightforward to support multiple deployments or future multi-tenancy. All data should be scoped to a tenant identifier, and all queries should filter by it. The tenant ID is configured at the application level (e.g. `"acme"`).

---

## 4. Features

### 4.1 PIN pad and authentication

The home screen is the primary kiosk interface — it's what the wall-mounted tablet displays at all times when nobody is interacting with it. It shows a large digital clock (current time and date) and a full-screen touch numpad for PIN entry.

**Requirements:**

- The numpad has digits 0-9 arranged in a phone/calculator layout, plus dedicated backspace, clear, and submit buttons.
- PIN entry dots (6 filled/unfilled circles) provide visual feedback of how many digits have been entered. When no digits are entered, a fingerprint icon is displayed as a visual hint.
- PIN auto-submits when the 6th digit is entered (no need to tap submit).
- If the PIN matches an employee, the app transitions to that employee's dashboard.
- If the PIN is invalid, a satisfying shake animation plays and a red "Invalid PIN" overlay briefly flashes over the numpad.
- After 3 failed attempts, the PIN pad locks for 5 minutes with a countdown timer displayed.
- The numpad must also accept keyboard/HID input (for use with barcode scanners or physical keyboards connected to the tablet).
- The special code `999` triggers a prompt to create a fire register (for emergency use — no further authentication required, because speed matters in an emergency).
- A "Visitors" button below the PIN pad links to the visitor sign-in flow.

**Identity session:**

Once authenticated via PIN, an ephemeral identity session is established in client-side state (not persisted across page reloads — this is a shared kiosk, sessions are short-lived). The session contains the employee's ID, name, roles, and team. From the session, the employee can:

- See their name and avatar (first initial in a coloured circle) in the top-left corner.
- Access a "Manage" link (top-right, visible only to managers/admins).
- Access an "Exit" button (top-right) to end their session and return to the PIN pad.

### 4.2 Employee dashboard

After PIN authentication, the employee sees a greeting ("Hi, {firstName}") and action buttons that change based on their current clock status:

| Current status  | Available actions                            |
|-----------------|----------------------------------------------|
| NOT_CLOCKED_IN  | **START DAY** (green)                        |
| CLOCKED_IN      | **END DAY** (red), **OFF PREMISES** (amber)  |
| ON_BREAK        | **ON PREMISES** (green)                      |

**Clock-in flow (start day):**
1. Create a new attendance session for the employee.
2. Record a "clock in for work" event.
3. Show a confirmation screen: large green check icon, "Clocked In!", personalised message ("Have a great day, {firstName}").
4. After 5 seconds, auto-redirect back to the PIN pad (session ends).

**Clock-out flow (end day):**
1. Record a "clock out for work" event.
2. Calculate total hours worked from all events in the attendance session.
3. Mark the attendance session as complete.
4. Show a confirmation screen: large red stop icon, "Clocked Out!", personalised message ("See you tomorrow, {firstName}").
5. After 5 seconds, auto-redirect back to the PIN pad.

**Start break flow (off premises):**
1. Record a "clock out for break" event.
2. Recalculate total hours on the attendance session.
3. Show a confirmation screen: yellow pause icon, "Break Started!", personalised message.
4. After 5 seconds, auto-redirect back to the PIN pad.

**End break flow (on premises):**
1. Record a "clock in for work" event on the existing attendance session.
2. Show a confirmation screen: green play icon, "Welcome Back!", personalised message.
3. After 5 seconds, auto-redirect back to the PIN pad.

**Hours calculation:** Working hours are calculated from pairs of clock-in and clock-out events. Time is rounded down to the nearest 15-minute interval (0.25 hours). Break periods (the gap between a break clock-out and the next clock-in) are excluded from the total.

### 4.3 Unattended timeout

After an employee authenticates, a thin progress bar appears along the bottom edge of the screen. It fills smoothly over 60 seconds of inactivity. At 80% (48 seconds), a toast notification asks "Are you still there?" with a "Still here!" button to reset the timer. At 100%, the session ends and the kiosk returns to the PIN pad.

This prevents the kiosk from being left on an employee's dashboard if they walk away without completing their action.

### 4.4 Fire register (activated via code 999)

The fire register is the most safety-critical feature of the entire application.

**Activation:**
Entering `999` on the PIN pad triggers a toast/prompt: "Create a Fire Register?" with a "Start Register" action. This bypasses all authentication — seconds matter in an emergency.

**Register creation:**
When confirmed, the system:
1. Creates a new presence register.
2. For **every employee in the system**, creates a presence check capturing:
   - Their current clocking status (clocked in, on break, or clocked out) — derived from their most recent clock event.
   - Their team assignment at that moment.
   - The timestamp of their most recent clock event.
   - `isPresent` defaults to false (unconfirmed).
3. For **every currently signed-in visitor**, creates a presence check with `isPresent` set to false.

**Register detail view:**
- A prominent headcount banner at the top: **"X / Y accounted for"** (e.g. "14 / 17 accounted for"), showing how many employee checks have been confirmed present out of the total.
- Four summary stat cards: Unconfirmed, On Break, Present, Total.
- A free-text notes field (auto-saves with debounce, ~800ms) for the warden to jot down context (e.g. "John at dentist appointment", "Sarah working from home").
- **Employees grouped by team.** Each group shows a table: Employee name, their clock status (Clocked In / On Break / Clocked Out as badges), and a present/not-present toggle icon. Tapping the icon toggles the state.
- **Visitors section** (if any signed-in visitors exist): Visitor name, Company, and a present/not-present toggle.
- A **"Finalise Register"** button that locks the register permanently.

**After finalisation:**
- The register becomes completely read-only — no more toggles, no editing notes.
- Displays the finalisation timestamp and the total duration of the headcount (time from register creation to finalisation).
- The record persists as a compliance audit trail.
- When the tablet reconnects to Wi-Fi, the entire register and all its presence checks sync back to the server.

**Critical offline requirement:** The fire register MUST work entirely from locally stored data with no network access whatsoever. All employee records, team records, visitor records, and recent attendance/clock event data must already be available on the device.

### 4.5 Presence registers (ad-hoc, non-emergency)

Separate from the 999 fire shortcode, users can also create ad-hoc presence registers through the normal UI. These serve the same purpose (headcount) but for non-emergency scenarios like all-hands meetings or site visits.

- **Register list:** Shows all registers with creation date, status (Active/Finalised), finalised date. Each has a "View" action.
- **History view:** Filters to only finalised registers. Shows creation date, duration (how long the headcount took), headcount summary (X/Y), and notes preview.

### 4.6 Visitor sign-in/out

The visitor page is accessible from the main PIN pad screen (no authentication required) and provides a tabbed interface:

**Sign-in tab:**
- Form fields: First Name, Last Name, Company Name (all required).
- Submitting creates a visitor record marked as signed in.

**Sign-out tab:**
- Lists all currently signed-in visitors.
- Each entry shows their name, company, and when they signed in.
- A "Sign Out" action records the sign-out timestamp and marks the visitor as signed out.

### 4.7 Auto clock-out

A background process runs once on page load (not repeated) that cleans up stale sessions from the previous day:

**Employee auto clock-out:**
- For each employee, find their latest attendance session and most recent clock event.
- If the latest event is from a **previous calendar day** AND the employee is still on shift (i.e. they haven't clocked out for work):
  - Record a "clock out for work" event.
  - Mark the attendance session as complete with a default of 8 total hours and a flag indicating the system performed the clock-out.

**Visitor auto sign-out:**
- For each currently signed-in visitor, if their sign-in was on a previous calendar day, automatically sign them out.

### 4.8 Management dashboard

The management dashboard is a separate section of the app intended for use on a **desktop browser** (not the tablet kiosk). It is accessible only to users with the `MANAGER` or `SUPER_ADMIN` role.

It uses a sidebar navigation layout with the following sections:

#### 4.8.1 Employee management

- **List view:** Table of all employees showing: Name, Email, Team, Roles (as badges), current Status (Clocked In / On Break / Clocked Out). Includes a text search that filters by name. Each row has edit and delete actions. Delete requires a confirmation dialog.
- **Create employee:** Form with: First Name, Last Name, Email, PIN (6 digits, numeric only, validated for uniqueness), Team (dropdown of existing teams), Role (dropdown: Employee / Manager / Super Admin).
- **Edit employee:** Same form, pre-filled with current values. Also has a delete option with confirmation.

#### 4.8.2 Team management

- **List view:** Table showing: Team Name, Member Count, Actions (edit, delete with confirmation).
- **Create team:** Form with a Name field.
- **Edit team:** Form pre-filled with current name.

#### 4.8.3 Timesheets

A weekly timesheet grid showing hours worked per employee per day.

- **Week navigation:** Left/right arrows to move between weeks. Displays the date range (e.g. "Mon 3 Feb - Sun 9 Feb 2026").
- **Grid:** Rows = employees, Columns = Mon through Sun + Total.
- **Current day highlight:** Today's column should be visually distinguished.
- **Hours display:** Shown to 2 decimal places (e.g. "7.50"). Empty cells show "-".
- **Footer row:** Column totals and grand total.
- **Calculation:** For each employee, find all attendance sessions that started within the selected week. Calculate hours from clock event pairs, rounding down to 15-minute intervals.

> **Important — timesheets and the data retention window:** Timesheets must be able to display historical data beyond the 7-day on-device retention window (see Section 6). When the user navigates to past weeks, data may not be available locally. The implementor must decide how to handle this — options include querying the server directly (requiring connectivity), a hybrid local/remote query layer, or accepting that historical timesheets require connectivity with appropriate messaging. The minimum requirement is that the current week's timesheet works from on-device data.

#### 4.8.4 Settings

An informational page displaying:
- App name, version, and tenant ID.
- Feature flags and their current state (e.g. auto clock-out: enabled/disabled).
- **Database management:**
  - Export local data as JSON.
  - Clear local data (wipe the on-device database and reload — server data is unaffected).

### 4.9 My Account (self-service)

Accessible to any authenticated employee via their avatar in the top-left corner. Allows employees to manage their own information without needing a manager:

- **Name** (first + last) — inline edit with save/cancel.
- **Email** — inline edit with save/cancel.
- **PIN change** — requires entering the current PIN first, then the new 6-digit PIN plus a confirmation entry. Validates: current PIN is correct, new PIN is exactly 6 digits, new PIN differs from the old one, confirmation matches, and the new PIN is not already taken by another employee.
- **Team** — read-only display.

The page has its own 60-second inactivity timeout that returns to the PIN pad.

### 4.10 Offline alert banner

When the device loses network connectivity, a persistent banner appears at the top of all pages:

> "You're offline — You can still use the app, your records will be synchronised when back online"

It should be visually prominent (e.g. red background, Wi-Fi-off icon) and disappear instantly when connectivity is restored.

---

## 5. UI/UX requirements

The UI quality matters. The app should feel **slick, polished, and purpose-built** — not like a generic CRUD admin panel. It should convey professionalism and inspire confidence (this is safety-critical software used by fire wardens during evacuations).

### 5.1 Two distinct contexts

The app has two distinct usage contexts that require different design approaches:

**Kiosk mode (tablet, full-screen, portrait):**
The PIN pad, employee dashboard, fire register, visitor sign-in, confirmation screens, and presence register views are all designed for a wall-mounted tablet used at arm's length. These screens must:
- Fill the entire screen with no visible browser chrome.
- Use very large touch targets (buttons should be easy to tap with a finger, not a cursor).
- Use large, readable text (the user is standing, not sitting at a desk).
- Feel responsive and tactile — button presses should have visual feedback (scale animations, colour transitions on tap).
- Be visually engaging. The home screen (PIN pad) is what people see mounted on the wall all day — it should look good. Use an animated gradient background, smooth transitions, and thoughtful visual design.
- Prevent accidental interactions: use `touch-manipulation` CSS to disable double-tap zoom, `user-select: none` on interactive elements, and avoid tiny click targets.

**Management mode (desktop browser):**
The management dashboard (employees, teams, timesheets, settings) is designed for use on a desktop/laptop browser by managers. These screens should:
- Use a conventional sidebar + main content layout.
- Use standard-sized form controls, tables, and text.
- Still maintain the same dark theme and colour palette for visual consistency.
- Feel functional and efficient — this is a back-office admin tool.

### 5.2 Theme and colour

- **Dark theme throughout.** Very dark background (near-black, e.g. `#06062B`). Cards and surfaces in dark gray tones. White text for primary content, muted gray for secondary text.
- **Amber accent** for primary actions, highlights, active states, and brand identity.
- **Green** for positive/affirmative actions (clock in, mark present, start day, save).
- **Red** for negative/destructive actions (clock out, delete, fire register emergency).
- **Animated background** on kiosk screens: a subtle, slowly animating gradient overlay (blues, reds, purples) that gives the PIN pad visual life without being distracting.

### 5.3 Animations and transitions

The app should use animations purposefully to create a polished feel:

- **PIN pad feedback:** Dots fill with colour as digits are entered. Invalid PIN triggers a shake animation on the entire numpad and a red overlay flash. Valid PIN could have a brief success flash.
- **Button press feedback:** Scale-down on press (`active:scale-95`), colour shift on tap, smooth transitions.
- **Page transitions:** Confirmation screens should appear with a smooth entrance. The progress bar (unattended timeout) should animate smoothly, not in discrete steps.
- **Toast notifications:** Should slide in/out smoothly from the bottom.
- **Loading states:** Use subtle spinners (e.g. a spinning ring in the accent colour) rather than static "Loading..." text.

### 5.4 Key kiosk UI components

- **Touch numpad:** A grid layout. The top area is the PIN display (dots or fingerprint icon). Below: digit buttons (0-9) arranged 7-8-9/4-5-6/1-2-3/0 with action buttons (backspace, clear, submit) along the right edge. The 0 key spans multiple columns, the submit key spans multiple rows. Buttons should be generously sized with rounded corners.
- **Current time display:** A large digital clock and date displayed prominently on the PIN pad screen.
- **Confirmation screens:** Full-screen, centred content: a large icon (check, stop, pause, play depending on action), large bold headline text, a personalised sub-message, auto-dismissing after 5 seconds.
- **Unattended timeout bar:** A thin (1-2px) coloured bar fixed to the bottom of the screen that grows smoothly from 0% to 100% width over 60 seconds.
- **Headcount banner (fire register):** A prominently styled counter showing "X / Y accounted for" in large text, acting as the visual centrepiece of the register.
- **Toast notifications:** Bottom-centre, dark-themed with rounded corners, used for success/error/info feedback.

### 5.5 Navigation structure

```
/ → redirects to /clocking

Kiosk screens:
  /clocking                          — PIN pad home screen
  /clocking/employee/:id             — Employee dashboard
  /clocking/employee/:id/clock-in    — Clock-in confirmation
  /clocking/employee/:id/clock-out   — Clock-out confirmation
  /clocking/employee/:id/start-break — Break started confirmation
  /clocking/employee/:id/end-break   — Break ended confirmation
  /clocking/employee/:id/my-account  — Self-service account page
  /clocking/visitor                  — Visitor sign-in/out
  /clocking/presence-registers       — Register list
  /clocking/presence-registers/new   — Create new register
  /clocking/presence-registers/:id   — Register detail (headcount)
  /clocking/presence-registers/history — Finalised register history

Management screens (desktop):
  /clocking/manage                   — Redirects to employees
  /clocking/manage/employees         — Employee list
  /clocking/manage/employees/create  — Create employee
  /clocking/manage/employees/:id     — Edit employee
  /clocking/manage/teams             — Team list
  /clocking/manage/teams/create      — Create team
  /clocking/manage/teams/:id         — Edit team
  /clocking/manage/timesheets        — Weekly timesheet grid
  /clocking/manage/settings          — App settings and diagnostics
```

---

## 6. Offline-first data architecture

This is the most architecturally significant aspect of the application and a key challenge for implementors.

### 6.1 Core requirement

All data mutations (clock in/out, create presence register, toggle presence checks, sign in visitor, CRUD operations on employees/teams, etc.) must work **instantly** with no network round-trip. The mutation must:

1. Apply immediately to the local on-device database.
2. Queue for sync to the server when connectivity is available.
3. Resolve any conflicts when the server acknowledges.

The user should never see a loading spinner when performing a mutation. The UI updates instantly from local data, and sync happens in the background.

### 6.2 On-device data retention (the 7-day window)

To prevent the on-device database from growing unbounded and causing performance degradation on tablet hardware, only a **rolling 7-day window** of time-series data should be kept on-device:

**Always kept in full (no retention limit):**
- Employees
- Teams
- Visitors
- Presence registers
- Presence checks

**Subject to a 7-day retention window:**
- Attendance sessions — only those created within the last 7 days.
- Clock events — only those with timestamps within the last 7 days.

Records older than 7 days are **not deleted from the server** — they simply aren't synced to the device. The server retains all historical data indefinitely.

**Why 7 days?** The fire register only needs the last ~24 hours of data to know who is currently clocked in. Seven days provides generous headroom. But on a tablet running continuously for months or years, syncing every clock event since deployment would eventually degrade local database performance. With ~100 employees generating ~200 clock events per day, that's ~73,000 records per year — too many for a smooth on-device experience.

### 6.3 The historical data challenge

Some features need data beyond the 7-day on-device window:

- **Timesheets:** Users can navigate to any past week. Weeks older than 7 days won't have attendance/clock event data available locally.
- **Presence register history:** Historical registers and their checks are kept on-device (no retention filter), so this works offline.

The implementor must decide how to solve the timesheet case. Possible approaches:
1. Query the server directly for historical weeks (requires connectivity — show a message if offline).
2. Build a hybrid query layer that reads locally when data is available and falls back to the server transparently.
3. Simply accept that past timesheets require connectivity, with clear messaging to the user.

The key constraint is that **the current week's timesheet must always work from on-device data**.

### 6.4 Multi-device real-time sync

Multiple tablets (and potentially desktop browsers for management) share the same backend. Changes made on one device must appear on all others within seconds.

When a device comes back online after being offline, it must sync bidirectionally:
- **Push:** Send any mutations that were made while offline to the server.
- **Pull:** Receive any changes made on other devices while this device was disconnected.

The sync mechanism must handle edge cases gracefully: the tablet being powered off mid-sync, conflicts from concurrent edits on different devices, and network instability.

---

## 7. Seed data

The application should include a seed script/mechanism that populates the database with demo data for development and testing.

**Teams (4):**
- Operations
- Platform
- Support
- Studio

**Employees (5):**

| Name          | Email                         | PIN    | Roles                           | Team       |
|---------------|-------------------------------|--------|----------------------------------|------------|
| Alice Johnson | alice.johnson@acme.com   | 420420 | SUPER_ADMIN, MANAGER, EMPLOYEE  | Operations |
| Bob Martinez  | bob.martinez@acme.com    | 220220 | MANAGER                         | Operations |
| Charlie Lee   | charlie.lee@acme.com     | 110110 | EMPLOYEE                        | Studio     |
| Dana Patel    | dana.patel@acme.com      | 330330 | EMPLOYEE                        | Support    |
| Evan Torres   | evan.torres@acme.com     | 550550 | EMPLOYEE                        | Platform   |

**Sample attendance data:**
- Alice: A complete work session for yesterday (9:00 clock in, 13:00 break start, 13:30 break end, 17:30 clock out, 8 hours total).
- Charlie: Clocked in today at 08:45 (still working, session not complete).

The seed should be idempotent — running it multiple times should upsert rather than create duplicates.

---

## 8. Configuration

The following values should be configurable (at minimum via a config file, environment variables, or constants):

| Setting                    | Default value | Description                                        |
|----------------------------|---------------|----------------------------------------------------|
| Tenant ID                  | `"acme"` | Identifies the deployment                          |
| Page timeout (seconds)     | 60            | Inactivity timeout before returning to PIN pad     |
| Confirmation timeout (sec) | 5             | How long confirmation screens display              |
| Max PIN length             | 6             | Number of digits in a PIN                          |
| Max PIN attempts           | 3             | Failed attempts before lockout                     |
| PIN lockout duration (sec) | 300           | How long the lockout lasts (5 minutes)             |
| Auto clock-out enabled     | true          | Whether stale sessions are auto-closed on load     |
| Data retention days        | 7             | Rolling window of attendance/event data on-device  |

---

## 9. Non-functional requirements

### 9.1 Performance

- The app must remain responsive on mid-range tablet hardware even after months of continuous use. This is the primary motivation for the 7-day on-device data retention window.
- PIN lookup and attendance status checks must feel instant (sub-50ms from local data).
- The UI must never block on a network request for core kiosk operations (clock in/out, fire register, visitor sign-in).

### 9.2 Reliability

- The fire register must work with zero network connectivity — this is non-negotiable.
- Local mutations must be durable — written to persistent on-device storage before being acknowledged to the user.
- The sync mechanism must handle ungraceful disconnections (tablet powered off, Wi-Fi drops mid-sync) without data loss.

### 9.3 Security

- PINs are validated client-side against the local database for instant response (no network round-trip for authentication).
- The management dashboard is gated by role checks.
- PIN changes require the current PIN.
- PINs are stored in plaintext (this is necessary for client-side validation — the threat model accepts this tradeoff given the kiosk environment).

### 9.4 Accessibility

- Large text and generous touch targets for arm's-length interaction on a tablet.
- High contrast between text and backgrounds.
- Keyboard/HID input support on the numpad (for barcode scanners and external keyboards).

---

## 10. Out of scope

The following are explicitly **not** required:

- User authentication beyond 6-digit PIN (no OAuth, no passwords, no login for external users).
- Multi-site support (the app assumes a single physical location).
- Reporting or analytics beyond the weekly timesheet grid.
- Push notifications.
- Tablet device management (MDM).
- Audit logging beyond presence register records.
- Data migration or import tooling.

---

## 11. Acceptance criteria

The following areas are critical to a successful implementation:

1. **Offline-first correctness:** The fire register must work with no network. Mutations must apply instantly with no loading spinners. Sync must recover gracefully after connectivity loss.
2. **Multi-device sync:** Changes on one tablet must appear on the other in real time.
3. **Data retention strategy:** On-device data must be bounded to prevent performance degradation. Historical data must remain accessible on the server for features that need it (e.g. timesheets for past weeks).
4. **UI/UX quality:** The kiosk interface must be polished, animated, and purpose-built for tablet use. It should feel like a professional product, not a prototype. Management pages should be functional and well-organised.
5. **Data model design:** The schema should be appropriate for the chosen technology. Relationships, constraints (e.g. PIN uniqueness), and query patterns must be handled correctly.
6. **Edge case handling:** Auto clock-out for stale sessions, PIN lockout after failed attempts, unattended timeout, 999 emergency shortcode, concurrent edits across devices, and offline mutations syncing back cleanly must all work.
7. **Code quality:** Clean separation of concerns, appropriate abstractions, idiomatic use of the chosen tech stack, and a maintainable code structure.
