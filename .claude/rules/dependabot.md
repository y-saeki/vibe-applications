---
paths:
  - ".github/dependabot.yml"
  - ".github/workflows/*.yml"
  - "**/Cargo.toml"
  - "**/package.json"
  - "**/Package.swift"
  - "**/project.yml"
---

# Keep Dependabot in step with the dependencies

`.github/dependabot.yml` is how this repository hears about new versions of what it depends
on, so it covers every dependency, and changing the dependencies changes it in the same
commit:

- A new manifest — a new application, or a new package manager inside one — gets an entry.
  So does a new kind of dependency an existing entry does not reach.
- A manifest that goes away takes its entry with it.
- Adding or removing a library re-reads the entries for its directory: a group that names
  the library is updated or dropped, and a library that has to move in step with another
  joins the other's group.
