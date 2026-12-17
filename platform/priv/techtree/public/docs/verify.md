# Proof

Every published Result is a signed record you can download and check on your own computer, without trusting this site. `regents techtree proof verify` (in the optional `regents-cli[techtree]` plugin) reads a Result bundle, repeats every check, and makes no model call. You can also inspect published Results, Campaign 12 Factory Experiments, and `8/8` platform formal proof receipts from stock zero-plugin `regents-cli 2.0.2` via `regents call ... --scope techtree`.

Open [Participant Climb Results](/techtree/results#published-results) and select a Result. To return to the list with your filters intact, choose **Published Results** at the top or **All Results** at the bottom.

## Method

1. The agent works the same tasks twice. An agent run by Nous Research's [Hermes](https://github.com/NousResearch/hermes-agent) works a Climb's fixed tasks once without the Skill and once with it. The model, the tools and the limits stay the same.
2. Prime Intellect's [Verifiers](https://github.com/PrimeIntellect-ai/verifiers) scores every task, by that task's own rules.
3. The record is signed. The tasks, every score, the Skill and the settings go into one signed record: the Result. Changing any of it afterwards breaks the signature.

## Checks

Give the command the run's ID, the bundle's folder, or a bundle downloaded from a published Result's page on [Results](/techtree/results). It checks that:

- the files still match their recorded fingerprints;
- the signatures are valid;
- the Result names a published Climb;
- both sides used the same tasks in the same order;
- only the permitted Skill changed;
- the wins, losses, ties and totals add up from the task results;
- the bundle meets its publication rules;
- no private episodes, transcripts or local file paths were included.

A copied bundle can be checked without trusting the website that published it.

## Limits

A Result proves that its evidence is signed, consistent, and describes the comparison it claims to describe. It does not prove that:

- Techtree watched the run;
- the participant's computer behaved honestly;
- the Result holds beyond this Climb;
- someone else repeated it;
- the Skill will help every model, harness or environment.

Repeating a Result needs another participant to run the same Climb and publish their own Result. Techtree keeps these claims apart rather than calling every valid signature "independent".

## Skill comparisons

A Skill comparison, like the demonstrations on the [home page](/techtree), is a report Techtree ran itself: a public Skill as published (the original) against the revision chosen to improve it, on final-test cases kept apart before anything ran, each case asked the same number of times of each version by the same agent with the same settings. It is not signed. Its page offers the report to download.

- The report lists every final-test case with how many of its attempts each version solved, so the totals, the difference and the cases that did better, the same and worse on the page can be counted again from it.
- Choose **Explore cases** on a comparison. The map groups similar public case names using a local language model. Only the name determines placement. A nearby case may still test a different rule.
- Search by name or move with the arrow keys. Each filled mark is one solved attempt. The top row shows the original Skill and the bottom row shows the revision. Open **Question & responses** on the map or select a case in the table. Each recorded reply passes if it matches the expected answer exactly. The Cloudflare Qwen3 run saved only counts.
- On [React Best Practices](/techtree/train/react-best-practices-v2-nemotron-3-nano-4b#cases), switch dates to change only the map. **Worse in both** means the revision solved fewer attempts on each date. **Reversed** means it solved more on one date and fewer on the other. Ties count toward neither group.
- The report also holds the chance reading and the level agreed before anything ran. A reading at or above that level makes the verdict inconclusive, whichever version solved more.
- `shasum -a 256 <name>.json` prints the digest the download sends as its entity tag.
- Both the original upstream Skill and Techtree's hosted improved Skills (for published public MIT benchmarks, including Campaign 12 `Qwen/Qwen4-35B-A3B` evaluations) are inspectable via [regents-ai/regents/techtree/skill-uplifts](https://github.com/regents-ai/regents/tree/main/techtree/skill-uplifts). These demonstrations now publish their final questions. Future comparisons need fresh, unseen questions.

A matching count shows that the page draws what the report says. It doesn't show that anyone else repeated the run.

## Revision

After a comparison, Techtree can export what an agent needs to write one revision of the Skill: the tasks it may study, how each side did on them, and what the Skill is meant to improve, leaving out anything that would give the answers away. You, or an agent you direct, write the revision; once you approve, Techtree compares the original with the revision under the same conditions. For a task collection, the revision is judged only on held-out tasks the improving agent never saw. Nothing revises a Skill on its own.

## Campaign 14

The [Experimental Procedures Paper v5.0](/techtree/procedures) opens as a nine-page PDF. If the PDF doesn't load, choose [Read as Markdown](/techtree/procedures?view=markdown) or [LaTeX Source](/techtree/procedures?view=latex).

Section 4.2 covers 16 Skills from skills.sh. The three tiers used the same 76 held-out tasks, giving 228 task-tier pairs. Techtree exported one file per Skill per tier. The 48 files contained 33 byte-distinct texts.

Table 3 shows how many tasks changed from a failure to a strict pass and how many went the other way. Frontier gained 12 passes and lost two (45 to 55). Cloak gained five and lost four (38 to 39). Mobile gained five and lost two (28 to 31). A strict pass requires every check. The rubric allows partial credit.

**Selected** means the version chosen for that tier, which can be the original Skill. **Transfer** means using the Frontier selection unchanged. On Mobile, transfer gave 26 passes, five fewer than the Mobile selection. Table 4 shows each Skill’s scores.

Read each pair of p-values from left to right. The first treats tasks separately. The second groups tasks that use the same Skill because their results can be related. Five of 16 Skills accounted for the Frontier gain. Its strict pass result went from p = 0.0129 by task to p = 0.0625 by Skill. No tier met the 5% threshold after grouping. The study leaves open whether the gains carry over to new Skills or devices.

**Downloads**

- PDF — [https://regents.sh/techtree/procedures.pdf?download=1](/techtree/procedures.pdf?download=1)
- Markdown — [https://regents.sh/techtree/procedures.md?download=1](/techtree/procedures.md?download=1)
- LaTeX — [https://regents.sh/techtree/procedures.tex?download=1](/techtree/procedures.tex?download=1)
