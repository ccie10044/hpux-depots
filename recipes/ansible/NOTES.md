# ansible on HP-UX 11.11

Current PyPI `ansible` / `ansible-core` require **Python >= 3.13**.
Porting Centre gcc 4.6.1 on this C3700 tops out around **Python 3.8**.

| Package | Version | Why |
|---------|---------|-----|
| python3 | 3.8.20 | Practical ceiling for gcc 4.6.1 |
| ansible-core | 2.13.13 | Last line with `requires_python >=3.8` |

Also stage `get-pip.py` and any runtime deps under `src/ansible-deps/`
(Jinja2, PyYAML, packaging, resolvelib, cryptography if feasible).
Cryptography may need rust or older wheels — try without first.
