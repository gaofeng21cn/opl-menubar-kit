# OPL MenuBar Kit Development & Agent Instructions

`opl-menubar-kit` (`gaofeng21cn/opl-menubar-kit`) is the shared Swift Package providing native macOS SwiftUI menu bar chrome, popover shells, status pills, and adaptive Liquid Glass components across One Person Lab desktop companions.

## Ownership & Boundaries

- **Pure Reusable UI & Menu Bar Primitives**: Keep components reusable, product-agnostic, and free of product-specific business logic, network endpoints, or hardcoded daemon state.
- **Zero Private Disclosure**: Never embed credentials, internal hostnames, private repository names, or personal `/Users/...` filesystem paths in source, previews, or tests.
- **macOS Compatibility**: Maintain clean Swift Package compilation (`Package.swift`) without introducing heavyweight external binary dependencies.

## Local Verification

Run before committing or opening a pull request:

```bash
swift build
swift test
```
