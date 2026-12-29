# Every-Monday Python Script-Writing Practice Guide + Resources

Starting **Monday, Jan 4, 2027** (automatically skipping **Jan 25** for Didi's Wedding), your VisionBoard has **20 progressive Monday script-writing drills** scheduled right inside every Monday's checklist.

## How to Practice (The "Blank-File 3-Pass Method")
1. **Pass 1 — Outline in Comments First (5 min):** Open a blank `.py` file and write `# Step 1... # Step 2...` comments describing the flow.
2. **Pass 2 — Code From Memory + Official Docs Only (40 min):** Fill in the code without peeking at the reference solution — use only the linked official docs & guides below.
3. **Pass 3 — Run, Break & Diff (10 min):** Run your script live, test 1 failure case (wrong password, missing file, bad row), then diff against the reference file.

---

## Core Python Scripting Reference Hub (Bookmark These!)
- **Official Python Tutorial & Stdlib (`pathlib`, `argparse`, `contextlib`, `signal`, `hmac`):** https://docs.python.org/3/tutorial/
- **Real Python (Best Practical Python Tutorials):** https://realpython.com/
- **ArjanCodes (Best Production Python Architecture on YouTube):** https://www.youtube.com/results?search_query=ArjanCodes+Python+production+scripts
- **Corey Schafer (Best Python Foundations, Context Managers, Decorators, Generators on YouTube):** https://www.youtube.com/results?search_query=Corey+Schafer+Python+context+managers+generators
- **AI Atlas (Visual Python & AI Tracks):** https://aiatlas.codefirsttech.ai/#/
- **AI Engineering From Scratch (Python AI & MCP Scripts):** https://aiengineeringfromscratch.com/

---

## Your 20-Monday Script Drills & Where to Learn Each One

| # | Monday Date | Script to Build From Scratch | Best Free Docs, Videos & Local Reference |
|---:|---|---|---|
| 1 | **Jan 4** | `db_connection.py` (`dotenv`, `getpass`, `@contextmanager`, `psycopg`) | [psycopg 3 Basic Usage](https://www.psycopg.org/psycopg3/docs/basic/usage.html) · [python-dotenv](https://pypi.org/project/python-dotenv/) · [Real Python Context Managers](https://realpython.com/python-with-statement/) · Ref: [db_connection.py](../scripts/db_connection.py) |
| 2 | **Jan 11** | `run_sql.py` CLI (`sys.argv`, `Path`, `notice_handler`, `dict_row`) | [Python `pathlib` Docs](https://docs.python.org/3/library/pathlib.html) · [psycopg Row Factories](https://www.psycopg.org/psycopg3/docs/advanced/rows.html) · [psycopg Notice Handlers](https://www.psycopg.org/psycopg3/docs/basic/usage.html) · Ref: [run_sql.py](../scripts/run_sql.py) |
| 3 | **Jan 18** | Bulk Seeder CLI (`argparse`, `cur.copy()`, `TRUNCATE RESTART IDENTITY`) | [Python `argparse` Tutorial](https://docs.python.org/3/howto/argparse.html) · [psycopg 3 COPY Docs](https://www.psycopg.org/psycopg3/docs/basic/copy.html) · Ref: [seed_data.py](../scripts/seed_data.py) |
| — | *Jan 25* | *Skipped — Didi's Wedding* | — |
| 4 | **Feb 1** | `pytest` + `conftest.py` + `@pytest.mark.parametrize` + `force_rollback` | [pytest Official Get Started](https://docs.pytest.org/en/stable/getting-started.html) · [pytest Parametrize Docs](https://docs.pytest.org/en/stable/how-to/parametrize.html) · [psycopg Transactions/Savepoints](https://www.psycopg.org/psycopg3/docs/basic/transactions.html) · Ref: [test_schema_constraints.py](../tests/test_schema_constraints.py) |
| 5 | **Feb 8** | YAML-driven DB Quality Checker (`pyyaml` + `psycopg.sql.Identifier`) | [PyYAML Docs](https://pyyaml.org/wiki/PyYAMLDocumentation) · [psycopg Dynamic SQL Composition](https://www.psycopg.org/psycopg3/docs/api/sql.html) · Ref: [test_data_quality_yaml.py](../tests/test_data_quality_yaml.py) |
| 6 | **Feb 15** | Streaming CSV/JSONL Processor (`yield` generators + `dataclasses`) | [Real Python Generators](https://realpython.com/introduction-to-python-generators/) · [Python `dataclasses` Docs](https://docs.python.org/3/library/dataclasses.html) · [Corey Schafer Generators (YouTube)](https://www.youtube.com/results?search_query=Corey+Schafer+Python+generators) |
| 7 | **Feb 22** | Async `httpx` Client (30 concurrent URLs + retries/backoff) | [HTTPX Async Support](https://www.python-httpx.org/async/) · [Real Python AsyncIO](https://realpython.com/async-io-python/) · [Tenacity Retry Library](https://tenacity.readthedocs.io/en/latest/) |
| 8 | **Mar 1** | Pydantic v2 `BaseSettings` + Structured JSON Logger | [Pydantic Settings Docs](https://docs.pydantic.dev/latest/concepts/pydantic_settings/) · [structlog Docs](https://www.structlog.org/en/stable/getting-started.html) · [ArjanCodes Logging (YouTube)](https://www.youtube.com/results?search_query=ArjanCodes+Python+logging+pydantic) |
| 9 | **Mar 8** | Webhook Sender & HMAC-SHA256 Signature Verifier | [Python `hmac` Docs](https://docs.python.org/3/library/hmac.html) · [Stripe Webhook Signature Verification Guide](https://docs.stripe.com/webhooks/signature) |
| 10 | **Mar 15** | JSON API Access-Log Analyzer CLI (`p50`/`p95`, 5xx report, CSV) | [Python `json` & `csv` Docs](https://docs.python.org/3/library/csv.html) · [Python `collections.Counter`](https://docs.python.org/3/library/collections.html) |
| 11 | **Mar 22** | Graceful-Shutdown Worker (`SIGTERM`/`SIGINT` + Redis queue) | [Python `signal` Module Docs](https://docs.python.org/3/library/signal.html) · [redis-py Official Guide](https://redis.readthedocs.io/en/stable/examples/connection_examples.html) |
| 12 | **Mar 29** | AWS `boto3` Helper (S3 Presigned URLs + Secrets Manager) | [Boto3 S3 Presigned URLs](https://boto3.amazonaws.com/v1/documentation/api/latest/guide/s3-presigned-urls.html) · [Boto3 Secrets Manager](https://boto3.amazonaws.com/v1/documentation/api/latest/reference/services/secretsmanager.html) |
| 13 | **Apr 5** | AWS `boto3` Cost Hygiene Auditor (idle EC2/EBS/RDS) | [Boto3 Paginators Guide](https://boto3.amazonaws.com/v1/documentation/api/latest/guide/paginators.html) · [AWS Well-Architected Cost Pillar](https://aws.amazon.com/architecture/well-architected/) |
| 14 | **Apr 12** | Idempotent Parquet / DuckDB ETL with Pydantic Validation | [DuckDB Python API Docs](https://duckdb.org/docs/api/python/overview.html) · [Start Data Engineering](https://www.startdataengineering.com/) |
| 15 | **Apr 19** | Kafka / Redpanda Producer & Consumer + Dead-Letter Topic | [Confluent Kafka Python Quickstart](https://developer.confluent.io/get-started/python/) · [Confluent Kafka 101 (Free)](https://developer.confluent.io/courses/apache-kafka/events/) |
| 16 | **Apr 26** | PySpark + Delta Lake `MERGE` Job (with Broadcast Join) | [PySpark Official Docs](https://spark.apache.org/docs/latest/api/python/) · [Delta Lake Python Quickstart](https://docs.delta.io/latest/quick-start.html) · [Darshil Parmar (YouTube)](https://www.youtube.com/results?search_query=Darshil+Parmar+PySpark+Delta+Lake) |
| 17 | **May 3** | Multi-Provider LLM Client Wrapper (retries, Pydantic, token cost) | [OpenAI Cookbook](https://cookbook.openai.com/) · [AI Engineering From Scratch](https://aiengineeringfromscratch.com/) · [Anthropic Structured Outputs](https://docs.anthropic.com/en/docs/build-with-claude/prompt-engineering/overview) |
| 18 | **May 10** | Raw `pgvector` Hybrid RAG Chunker & RRF Search Script | [pgvector GitHub Docs](https://github.com/pgvector/pgvector) · [AI Atlas (Animated RAG)](https://aiatlas.codefirsttech.ai/#/) · [AI Engineering From Scratch](https://aiengineeringfromscratch.com/) |
| 19 | **May 17** | Custom Python MCP Server (`FastMCP` + safe Postgres tools) | [Official MCP Python SDK](https://modelcontextprotocol.io/introduction) · [Hugging Face MCP Course (Free)](https://huggingface.co/learn) · [AI Engineering From Scratch](https://aiengineeringfromscratch.com/) |
| 20 | **May 24** | Automated RAG/Agent Eval Runner (`golden.jsonl`, Recall@5, cost) | [DeepLearning.AI Evals Short Courses](https://www.deeplearning.ai/short-courses/) · [Langfuse Eval Docs](https://langfuse.com/docs) · [Chip Huyen AI Evals Blog](https://huyenchip.com/blog/) |
