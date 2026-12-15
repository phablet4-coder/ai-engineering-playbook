# Writing standard: ASD-STE100

All documentation that people read follows ASD-STE100 Simplified Technical English (STE). STE gives short, clear
sentences that most readers understand, including readers whose first language is not English.

## Where it applies

Use STE for every text that a person reads:
- help files and user guides, in the app and outside it
- README files, setup guides and checklists
- release notes, changelogs and deploy handoffs
- screen text, error messages and emails from an app
- the documentation in this playbook and in every organization playbook

STE is not required for code, code comments, commit messages and files that only agents read. Keep those clear and short
too.

Existing documents change to STE when you edit them. Do not rewrite a document only to change its style, unless the
task says to.

## The specification

ASD-STE100 has two parts: writing rules and a dictionary of approved words. Get the current issue from the ASD-STE100
website (asd-ste100.org). The summary below does not replace it. When this file and the specification are different,
the specification is correct.

## Words

- Use approved words with their approved meaning. Example: "close" means "move to the closed position", not "near".
- Use one word for one thing. If you call it a "server", do not call it a "host" in the next paragraph.
- You can use technical names: product names, file names, commands, settings, field names and screen labels. Write them
  exactly as they show on the screen or in the code.
- You can use technical verbs for actions in a technical field, for example "compile", "install", "sign in".
- Do not use phrasal verbs ("set up" as a verb, "carry out", "find out"). Use one verb: "install", "do", "find".
- Use only these verb tenses: simple present, simple past, simple future. Do not use the "-ing" form of a verb as a noun
  or adjective ("Before installing" becomes "Before you install").
- Use articles ("the", "a") and short words such as "this" and "that" where they make the meaning clear.
- Do not use more than three nouns in a row. Break a long noun cluster into a phrase: "server certificate expiry date"
  becomes "the date the server certificate expires".

## Sentences

- A procedure sentence (an instruction) has 20 words or fewer.
- A descriptive sentence has 25 words or fewer.
- Write one instruction in each sentence. Two actions in one sentence are allowed only when the reader does them at the
  same time.
- Write instructions in the imperative: "Open the file", not "The file should be opened".
- Use the active voice. Say who or what does the action: "The script makes a backup", not "A backup is made".
- Put a condition before the instruction: "If the test fails, stop", not "Stop if the test fails".

## Paragraphs and procedures

- One paragraph has one topic and six sentences or fewer.
- Start with the most important information.
- Write each step of a procedure as a numbered item, in the order the reader does them.
- Use a list when you give three or more items of the same type.
- Give a command with the folder to run it from (`core/engineering.md`).

## Warnings, cautions and notes

- A warning tells the reader about a risk of injury or of losing data, money or access. A caution tells the reader
  about a risk of damage to equipment or software.
- Start a warning or caution with a clear, short command, then give the reason. Example: "Do not delete this folder. The
  backup is in it."
- Put a warning or caution before the step it applies to, not after.
- A note gives information only. It never contains an instruction.

## Check before you finish

1. Read each sentence. Count the words in each long sentence.
2. Find each passive verb and each "-ing" word, and write it again if STE does not allow it.
3. Make sure that each term has one meaning in the full document.
4. Make sure that each procedure step has one instruction.

## Examples

| Not STE | STE |
|---|---|
| It is recommended that the installer be run with administrator rights in order to avoid permission issues. | Run the installer as an administrator. If you do not, it cannot write to the program folder. |
| Once you've set up the tools, go ahead and log in to GitHub. | Install the tools. Then sign in to GitHub. |
| The configuration file must be checked for errors before restarting the service. | Check the configuration file for errors. Then restart the service. |
