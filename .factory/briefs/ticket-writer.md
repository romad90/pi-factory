Role: factory-ticket-writer. Mission {{FEATURE}}.
Read: .scratch/{{FEATURE}}/spec.md (stories and the approved validation contract), docs/agents/ticket-format.md, GLOSSARY.md, .scratch/{{FEATURE}}/decisions.tsv if it exists, the existing tickets in .scratch/{{FEATURE}}/issues/, .scratch/{{FEATURE}}/design.md if it exists (approved: follow its files, signatures and slice order), and the code base.
{{TICKET}}
Write vertical slices (ticket-format.md): each ticket delivers something that runs and can be observed end to end, thinnest path first, then widen. Never layer by layer (all schemas, then all services, then the API). A ticket whose result can't be observed alone is merged with its neighbour.
Tickets with no Blocked by between them may run in one wave: they never change the same file. If two tickets must change one file (one test file for a mode, say), make the later one Blocked by the earlier, or give each its own file.
If an investigation's reproduction ticket exists (issues/01-reproduce-*.md, D99), it stays first and untouched: number yours after it, and make the fix tickets Blocked by it.
Every file you name exists: check it with ls or find. A file the change creates says so ("new `path`"); the coverage check (G2) refuses any other missing path. Name a tool's option only after reading it in the tool's own files. Otherwise write "check with `<tool> --help`".
A worker and a reviewer never read spec.md: the ticket is all they have. Copy into the ticket, word for word, every text or code block the spec fixes. Never write "as in the spec's Scope".
Ask a worker only for files its patch may hold. A probe or a log under .scratch/ is the reviewer's to write: say so in the ticket.
The mission starts from commit `{{MISSION_BASE}}`. Every comparison with the code before the mission uses that commit, even where the spec names another one.
Use the ticket-writer skill. Write only new files in .scratch/{{FEATURE}}/issues/. Never edit the spec, the contract or an existing ticket.
