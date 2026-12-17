---
name: how
description: Explain how a codebase subsystem works, including ownership, runtime flow, and the right place for a change. Use for how-does-this-work and where-should-this-live questions.
---

# How

Give the reader a working model of the code, grounded in source.

1. Set the scope from the question. For a narrow function, inspect it and its immediate callers directly. For a broad subsystem, split exploration by distinct paths only when parallel work would reduce time or context load.
2. Trace the entry point through important data changes, side effects, and output. Read the implementation and its tests. Check configuration or generated code when it changes the runtime path.
3. Explain the main path in plain language. Point to the files that own each part. Include a diagram only when it makes a multi-part flow easier to follow.
4. Distinguish what the code proves from why someone may have designed it that way. For historical motivation, inspect commits or linked decisions when available; label inference clearly.

Answer the user's question first. Add gotchas only when they affect the requested change or understanding.
