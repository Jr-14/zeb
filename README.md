# Zeb
Bringing web tooling to binaries.

# Why
It doesn't make sense that functionalities like `decodeURI` needs a node/bun runtime or even worse, a website in order
to decode/encode a URI. A simple binary that allows you to do this makes sense.

# Build From Source
**Requirements**
- zig 0.17.1

From the root of the repository run

```bash
zig build
```


# CLI usage
```text
zeb <encode|decode> <uri|uri-component> [value]
```

- `uri`: encode or decode a complete URI, preserving reserved characters such as `/`, `?`, and `&` (including their percent-encoded forms when decoding).
- `uri-component`: encode or decode an individual value, including reserved characters.

Quote argument values to prevent the shell from interpreting spaces or special characters. Results are printed to standard output with a trailing newline.

```sh
zeb encode uri 'https://example.com/hello world?q=hello world'
# https://example.com/hello%20world?q=hello%20world

zeb decode uri 'https://example.com/hello%20world'
# https://example.com/hello world

zeb encode uri-component 'hello /world?'
# hello%20%2Fworld%3F

zeb decode uri-component 'hello%20%2Fworld%3F'
# hello /world?
```

Use `uri-component` for a query parameter value or a single path segment. Unlike `uri`, it escapes separators so they remain part of the value:

```sh
zeb encode uri 'https://example.com/search?q=tea&coffee'
# https://example.com/search?q=tea&coffee

zeb encode uri-component 'tea&coffee'
# tea%26coffee
```

# Testing
Official ECMAScript Conformance Test Suite - https://github.com/tc39/test262
