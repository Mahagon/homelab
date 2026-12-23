# Accessibility

This repository has no user interface of its own. What people read here is
Markdown documentation, configuration files and one architecture diagram, and
they should work with screen readers, keyboard navigation and zoom as rendered
by GitHub.

What the repository does:

- Documentation uses headings in order, plain-text tables and fenced code
  blocks, so screen readers can navigate it.
- The architecture diagram (`docs/diagrams/architecture.svg`) has a title and a
  description for assistive technology. Its Mermaid source
  (`docs/diagrams/architecture.mmd`) is linked from the README and describes
  the same relationships as text.
- Information is not conveyed by color alone.

Known limitation: the diagram's text description is short and doesn't list
every connection. The Mermaid source is the complete text version.

The apps this lab deploys (Home Assistant, Paperless-ngx, Jellyfin and others)
are upstream projects. Report accessibility problems in them to the upstream
project.

If something in this repository is hard to use with your setup, open an issue
and describe the barrier and the assistive technology you use.
