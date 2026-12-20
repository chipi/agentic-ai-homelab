# Page skeletons

Start a new page from the skeleton of its type. Replace every angle-bracket line; delete sections that do
not apply rather than leaving them empty.

## How-to

```markdown
# <Verb> <object>

<One sentence: what this does and when you need it.>

## Before you start

- <Access, tool or state the reader needs, with how to check it>

## Steps

1. <Imperative action.>

   ```bash
   <command>
   ```

   <What the reader sees when it worked.>

2. <Next action.>

## Check the result

<The command or view that proves it worked, and its expected output.>

## If something goes wrong

| Symptom | Cause | Fix |
| --- | --- | --- |

## Related

- <Link to the reference and the explanation for this task>
```

## Reference

```markdown
# <The thing>

<One sentence: what it is and where it lives in the code (path).>

| Name | Type | Default | Description |
| --- | --- | --- | --- |

<Order rows like the source. Every default names where it is set.>

## Limits

<Hard limits and what happens at them.>
```

## Explanation

```markdown
# How <subject> works

<Two or three sentences: the problem it solves and the one idea behind it.>

## <The model, in the reader's terms>

<A diagram (mermaid) where the shape matters.>

## Why it is built this way

<The constraints and trade-offs.>

## Alternatives considered

<What was rejected and why.>

## Related

<The how-tos and reference that act on this.>
```

## Tutorial

```markdown
# <Outcome>, step by step

By the end you have <concrete result>. It takes about <time>.

## What you need

## 1. <First stage>
## 2. <Next stage>

## What you built

<One paragraph, then links to the how-tos for real use.>
```

## README

```markdown
# <Project>

<One sentence: what it is. One sentence: who it is for.>

## Quick start

<The shortest path to a first result: install, one command, the expected output.>

## Documentation

- **Tutorials:** <link>
- **How-to guides:** <link>
- **Reference:** <link>
- **Explanation and design:** <link to architecture and ADR index>

## Status and support

<What is stable, what is not, where to report problems.>

## License
```

## ADR

The repo's own ADR template wins (the `new-doc` skill places and numbers it). Its context section is
explanation (T7), written for a reader who was not there (R1): the problem and the forces, not who said
what in which session.
