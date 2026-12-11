# epics4nasa

Tutorials, design documents and demos for setting up an EPICS development
and deployment environment for NASA, written by Observatory Sciences.

## Contents

| Path | What it holds |
| --- | --- |
| `src-docs/` | Each document as Markdown: the text to read, diff and review. |
| `pdf-docs/` | Released versions of the documents as formatted PDFs, named `<document>-v<version>.pdf`. |
| `opcua-sim/` | A small OPC UA server that simulates a heater, used by the OPC UA Demo IOC tutorial. |

## Documents

| Document | Markdown | PDF |
| --- | --- | --- |
| EPICS Host Configuration Design: how the Linux hosts that develop and run EPICS are set up, with a step-by-step host setup tutorial | [epics-host-configuration.md](src-docs/epics-host-configuration.md) | [v0.2](pdf-docs/epics-host-configuration-v0.2.pdf) |
| OPC UA Demo IOC: a tutorial that builds a small IOC connecting five PVs to an OPC UA server | [opcua-demo-ioc.md](src-docs/opcua-demo-ioc.md) | [v0.1](pdf-docs/opcua-demo-ioc-v0.1.pdf) |

Each document starts with a revision table. The Markdown can be ahead of the
latest PDF, which is the last released version.

## OPC UA simulation

`opcua-sim/opcua-sim.py` serves the five heater nodes the OPC UA Demo IOC
tutorial expects (namespace 2, no security). It is throwaway demo code for
checking an IOC against a server, not a model of real hardware. Run it with
[uv](https://docs.astral.sh/uv/):

```bash
cd opcua-sim
uv run opcua-sim.py
```

Appendix B of the tutorial explains how to use it.

## License

MIT, see [LICENSE](LICENSE).
