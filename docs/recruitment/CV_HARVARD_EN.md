# MAI NGUYEN BINH TAN
**SOFTWARE ENGINEER | .NET BACKEND DEVELOPER**
Vietnam | binhtan5734@gmail.com | https://github.com/imtarget05

## PROFESSIONAL SUMMARY
Entry-level Software Engineer with hands-on experience in C#, ASP.NET Core 8, Microsoft SQL Server 2022, and relational database engineering. Experienced in implementing transactional business workflows, concurrency control, idempotency, secure REST APIs, and automated integration testing. Focused on building reliable, maintainable healthcare information systems.

## EDUCATION
**University of Information Technology – VNU-HCM**
B.Eng. in Computer Networks and Communications | 2026
Graduation Thesis: Operational Contracts with Verifiable Evidence for Microservices Deployments on Kubernetes.

## TECHNICAL SKILLS
- **Languages:** C#, SQL, T-SQL, Python, JavaScript, Dart
- **Backend:** ASP.NET Core 8 (Minimal API & Web API), Dapper, Entity Framework Core, LINQ, Node.js, REST APIs
- **Databases:** Microsoft SQL Server 2022, Oracle, PostgreSQL, MongoDB
- **Database Engineering:** Stored Procedures, Views, Indexing, CTE, Window Functions, ACID Transactions, RowVersion, Locking, Backup & Recovery
- **Testing & Security:** xUnit, SQL Server Integration Testing, JWT, PBKDF2 SHA-256, RBAC, Idempotency, Parameterized Queries
- **Tools & DevOps:** .NET CLI, Visual Studio Solution (`.sln`), Git, Docker Compose, Nginx, GitHub Actions, IIS (documented)

## SELECTED PROJECTS

**MiniERP – Medical Inventory & Hospital Supply Management (Portfolio Simulation)**
*C#, ASP.NET Core 8, SQL Server 2022, Dapper, Oracle, Docker* | https://github.com/imtarget05/MiniERP-Manufacturing-Warehouse (branch: `feature/healthcare-sqlserver`)
- Addressed inventory discrepancies, expired medical supplies, and duplicate receipts by designing a SQL Server 2022 schema with **23 tables, 3 views, and 5 T-SQL stored procedures** alongside the existing Oracle backend.
- Implemented FEFO allocation (`UPDLOCK, HOLDLOCK`), ACID transaction rollback, idempotency keys, separation-of-duties approval, lot recall, PBKDF2/JWT auth, and a real-API dashboard page (`dashboard/healthcare.html`).
- Verified **232/232 automated tests** (**224** legacy Oracle unit/contract + **8** real SQL Server 2022 integration tests) with **0 build warnings/errors** and verified SQL Server backup/restore row-count integrity.

**Health Tracker – Patient Health Tracking & Appointment API (Portfolio Simulation)**
*C#, ASP.NET Core 8, Entity Framework Core, SQL Server 2022, LINQ, Flutter, Node.js* | https://github.com/imtarget05/Health-Tracker-App-v1.2 (branch: `feature/dotnet-healthcare-api`)
- Addressed duplicate appointment bookings and unauthorized patient record access by building an independent ASP.NET Core 8 healthcare API module (`services/healthcare-dotnet-api/`) preserving the existing Flutter, Node.js, and AI stack.
- Implemented a SQL Server filtered unique index (`UX_Appointments_Doctor_Slot_Active`), `ROWVERSION` optimistic concurrency, idempotent booking, automatic BMI calculation, and a Flutter HTTP integration client.
- Verified **6/6 automated tests** (**4** unit + **2** real SQL Server 2022 EF Core concurrency tests) confirming conflict prevention and cancel-vs-reschedule concurrency detection.

## LANGUAGES
Vietnamese (Native) | English (Technical documentation and reading)
