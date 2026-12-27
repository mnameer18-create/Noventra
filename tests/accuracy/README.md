# Accuracy test of the gap check
Everything here is made up. `set.json`: a policy of 187 sections and 44 rules (used to improve the check). `unseen.json`: 34 more rules; answers fixed before the improvement (commit 9bbcf3e), never used to adjust it. `results-2026-12-27.json`: every answer.

| Check | Right | Gaps found (35) | False alarms (39 met rules) |
|---|---|---|---|
| Old AI check (8 sections) | 59 of 78 | 35 | 10 |
| New AI check, whole policy | 75 of 78 | 35 | 3 |
| The same again | 75 of 78 | 35 | 3 (the same three) |
| Short version of the policy (58 sections) | 75 of 78 | 35 | 3, one of them right because the short text names one office only |

First version of the new check, before improving: 32 of 44 on `set.json`. Run 2 to 6: 2 = first version and old check, 3 = improved, 4 = unseen rules, 5 = repeat, 6 = short policy.
Cost: about US$0.013 a clause with the long policy, US$0.016 with the short one; about 10 seconds each. Whole test: about US$4.25.
Limits: one made-up policy, one language, clear rules. Real documents are harder.
