<div align="center">

# Online Voting System

**Paper chits replaced with a serverless ballot: atomic vote writes, attendance-gated eligibility, `$0` offline demo.**

[![CI Pipeline](https://img.shields.io/github/actions/workflow/status/prathameshlonare/Online-voting-system/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/prathameshlonare/Online-voting-system/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-green?style=flat-square)](LICENSE.txt)
[![Live Demo](https://img.shields.io/badge/Demo-prathameshlonare.me%2Fvoting-2563eb?style=flat-square)](https://prathameshlonare.me/voting/)

</div>

Built to replace manual paper-chit departmental elections (President, Secretary) at RCERT with an AWS serverless backend and React frontend, then hardened with atomic DynamoDB transactions, mocked Lambda tests + Bandit SAST, a 2-stage Nginx container scanned by Trivy, and offline-validated Terraform IaC. No live AWS infrastructure is deployed (`$0` billing); the live portfolio demo runs locally in the browser using `frontend/src/mocks/`.

**Live Demo (`$0` mock mode):** https://prathameshlonare.me/voting/
- **Student:** `student@rcert.edu` / `password123`
- **Admin:** `admin@rcert.edu` / `admin123`

![System Architecture](screenshots/architecture%20diagram/system_architecture.png)

## What it does

| Layer | How | Why it matters |
|---|---|---|
| **Frontend & Demo** | React 18, MUI, React Router v6 (`homepage: "/voting"`) | Runs `$0` offline via `src/mocks/`; `REACT_APP_API_URL` switches `VoteForm` and `AdminDashboard` API calls to `src/api/httpClient.js` |
| **Eligibility Gate** | Cognito Pre-SignUp (`validateStudentRegistration.py`) + S3 attendance CSV (`checkEligibility.py`) | Blocks unregistered IDs at signup and checks attendance percentage against DynamoDB `Config` threshold before voting |
| **Atomic Ballot** | `submitVote.py` uses DynamoDB `transact_write_items` with `ConditionExpression='attribute_not_exists(student_id)'` | Eliminates the `get_item` + `batch_writer` race condition; President and Secretary votes commit together or reject with `409` |
| **Admin Controls** | `startElection`, `stopElection`, `declearResult`, `resetElectionCycle`, `addCandidate`, `uploadStudentMaster` | Enforces election state transitions (`NOT_STARTED -> RUNNING -> STOPPED -> RESULTS_DECLARED`) and resets votes per cycle |
| **Container** | 2-stage `frontend/Dockerfile` (`node:20-alpine` -> `nginx:alpine` + `apk upgrade --no-cache`) | Overrides `PUBLIC_URL=/`, exposes `/health` and SPA fallback, and drops image disk usage by `93.9%` |
| **IaC (Plan-only)** | Modular Terraform in `infra/terraform/` (`offline_plan=true`) | Models 88 AWS resources (5 DynamoDB tables, S3 bucket, Cognito pool, 12 Lambdas, API Gateway, CloudWatch alarms) with `$0` AWS spend |
| **CI Gate** | 4 parallel GitHub Actions jobs in `.github/workflows/ci.yml` with zero `\|\| true` | Fails on any Jest error, Python compile/pytest/Bandit issue, Trivy `CRITICAL`/`HIGH` CVE, or Terraform lint/plan failure |

## Verified Engineering Metrics

| Area | Measurement | Verification Command / Source |
|---|---|---|
| **CI Pipeline** | `4/4` jobs green in `1m 12s` (`Frontend` `41s`, `Backend` `11s`, `Docker + Trivy` `1m 12s`, `Terraform` `22s`) | GitHub Actions (`209d850`) |
| **Frontend Tests & Build** | `8/8` Jest suites, `34/34` passed (`31.2s`), `16.17%` stmt coverage; `422.72 kB` gzipped JS across 4 bundles | `yarn test --watchAll=false --coverage && yarn build` (`ac302dd`) |
| **Backend Tests & SAST** | `9/9` pytest cases passed (`3.78s`, mocked `boto3`); `0` Bandit issues across `1,342` LOC (`0` `#nosec`) | `python -m compileall -q backend/lambda && pytest backend/tests -v && bandit -r backend/lambda/` (`4190557`) |
| **Docker Image Size** | `1.86 GB -> 113 MB` unpacked disk usage (`93.9%` smaller); `250 MB -> 31.1 MB` content size (`87.6%` smaller) | `docker images` (`voting-single` vs `voting-multi`, `bf704b3`) |
| **Trivy CVE Remediation** | `13 HIGH -> 0 CRITICAL, 0 HIGH` fixable CVEs (`ignore-unfixed: true`) after `apk upgrade --no-cache` | `aquasecurity/trivy-action@v0.36.0` (`0fc6aed`) |
| **Terraform IaC** | `88` managed resources (`Plan: 88 to add, 0 to change, 0 to destroy`); `fmt -check` and `validate` passed | `terraform fmt -check && terraform validate && terraform plan -var="offline_plan=true"` (`209d850`) |

## Quick Start

**1. Frontend Demo (Offline Mock Mode, `$0` AWS):**
```bash
git clone https://github.com/prathameshlonare/Online-voting-system.git
cd Online-voting-system/frontend
yarn install --frozen-lockfile
yarn start
```

**2. Production Container (Nginx + `/health` + SPA Fallback):**
```bash
docker build -t voting-multi frontend
docker run -d --name voting-app -p 8080:80 voting-multi
curl http://localhost:8080/health   # {"status":"ok"}
```

**3. Backend Tests & SAST (Windows PowerShell / Linux):**
```powershell
python -m venv backend/.venv
# Windows: .\backend\.venv\Scripts\python.exe -m pip install -r backend/requirements-dev.txt
# Linux:   ./backend/.venv/bin/python -m pip install -r backend/requirements-dev.txt
pytest backend/tests -v
bandit -r backend/lambda/
```

**4. Terraform Offline Verification (`$0` AWS Credentials Needed):**
```bash
cd infra/terraform
terraform init
terraform fmt -check
terraform validate
terraform plan -var="offline_plan=true"
```

<details>
<summary><b>API & Lambda Handlers (11 REST endpoints + 1 Cognito trigger)</b></summary>

| Handler (`backend/lambda/`) | Trigger | Auth | Tables / Storage |
|---|---|---|---|
| `validateStudentRegistration.py` | Cognito `PreSignUp` | Cognito | `Attendance` (`ELIGIBILITY_TABLE_NAME`) |
| `getCandidate.py` | `GET /candidates` | None | `Candidates` |
| `addCandidate.py` | `POST /candidates` | Cognito (`admin`) | `Candidates` |
| `checkEligibility.py` | `GET /eligibility` | Cognito (Student) | `Config`, S3 attendance CSV |
| `getElectionStatus.py` | `GET /election/status` | Optional | `Config` |
| `startElection.py` | `POST /election/start` | Cognito (`admin`) | `Config` |
| `stopElection.py` | `POST /election/stop` | Cognito (`admin`) | `Config` |
| `declearResult.py` | `POST /election/declare` | Cognito (`admin`) | `Config` |
| `resetElectionCycle.py` | `POST /election/reset` | Cognito (`admin`) | `Config`, `Votes` |
| `submitVote.py` | `POST /vote` | Cognito (Student) | `Config`, `Votes` (`TransactWriteItems`) |
| `getVotingResults.py` | `GET /results` | Cognito | `Votes`, `Candidates` |
| `uploadStudentMaster.py` | `POST /upload` | Cognito (`admin`) | `Users`, `Attendance` |

</details>

<details>
<summary><b>Engineering Tradeoffs & Incident RCAs</b></summary>

| Decision / Incident | Chose | Rejected | Why |
|---|---|---|---|
| Duplicate vote guard | `transact_write_items` with `ConditionExpression='attribute_not_exists(student_id)'` | `get_item` + `batch_writer` or two separate `put_item` calls | `BatchWriteItem` rejects conditions; sequential `put_item` risks half-voted state if Secretary fails after President succeeds |
| Trivy `13 HIGH` CVEs in `nginx:alpine` | `RUN apk upgrade --no-cache` in `runner` stage | Setting `exit-code: '0'` or ignoring CVEs | Patched all 13 fixable `busybox`, `openssl`, and `libxml2` CVEs in Alpine 3.24 repos while keeping `exit-code: '1'` strict |
| Portfolio `$0` hosting vs. live AWS | Keep `src/mocks/` active (`Auth`, `Storage`, `Hub`) and switch `VoteForm`/`AdminDashboard` via `REACT_APP_API_URL` | Always-on API Gateway + Cognito + DynamoDB | Eliminates ongoing AWS cost for a public portfolio demo while retaining real backend handlers and Terraform IaC |
| Offline Terraform CI gate | `var.offline_plan` skipping STS/metadata checks and avoiding `aws_caller_identity` | Requiring live AWS IAM secrets or `fmt`/`validate` only | Verifies full 88-resource dependency graph (`plan`) in GitHub Actions with zero credentials or cloud spend |
| PowerShell `py_compile` failure | `python -m compileall -q backend/lambda` | `python -m py_compile backend/lambda/*.py` | PowerShell does not expand `*.py` for native binaries (`Errno 22`); `compileall` works identically on Windows and Ubuntu CI |

</details>

<details>
<summary><b>Repo Map & Environment Variables</b></summary>

```text
.github/workflows/ci.yml        4-job CI pipeline (Frontend, Backend, Docker+Trivy, Terraform)
backend/lambda/*.py             12 Python 3.12 Lambda handlers
backend/tests/test_lambdas.py   9 pytest unit tests with mocked boto3/S3/JWKS
backend/requirements*.txt       Runtime (boto3, requests, python-jose) + dev (pytest, bandit)
frontend/src/                   React 18 app, Jest tests (8 suites), src/mocks/ + src/api/
frontend/Dockerfile             2-stage node:20-alpine -> nginx:alpine build (PUBLIC_URL=/)
frontend/nginx.conf             /health endpoint, 1y static cache, SPA try_files fallback
infra/terraform/*.tf            7 modular IaC files (88 AWS resources, local state, offline_plan)
screenshots/                    System architecture diagram + 8 UI screens
```

**Lambda Environment Variables:**
`COGNITO_USER_POOL_ID`, `COGNITO_APP_CLIENT_ID`, `COGNITO_REGION`, `CONFIG_TABLE_NAME`, `VOTES_TABLE_NAME`, `CANDIDATES_TABLE_NAME`, `USERS_TABLE_NAME`, `ATTENDANCE_TABLE_NAME`, `ELIGIBILITY_TABLE_NAME`, `S3_BUCKET_NAME`, `S3_ATTENDANCE_FILE_KEY`.

</details>

<details>
<summary><b>Screenshots (8 screens)</b></summary>

| Screen | Preview |
|---|---|
| **Login** | <img src="screenshots/voting%20app%20photos/login_page.jpeg" width="380" alt="Login Page" /> |
| **Sign Up & OTP** | <img src="screenshots/voting%20app%20photos/sign_up.jpeg" width="380" alt="Sign Up" /> |
| **Welcome** | <img src="screenshots/voting%20app%20photos/welcome_page.jpeg" width="380" alt="Welcome Page" /> |
| **Vote Form** | <img src="screenshots/voting%20app%20photos/vote_form.jpeg" width="380" alt="Vote Form" /> |
| **Vote Confirmation** | <img src="screenshots/voting%20app%20photos/vote_result.jpeg" width="380" alt="Vote Result" /> |
| **Results** | <img src="screenshots/voting%20app%20photos/results.jpeg" width="380" alt="Results" /> |
| **Election Control** | <img src="screenshots/voting%20app%20photos/election_control.jpeg" width="380" alt="Election Control" /> |
| **Add Candidate** | <img src="screenshots/voting%20app%20photos/add_candidate.jpeg" width="380" alt="Add Candidate" /> |

</details>

---

**Author:** Prathamesh Lonare ([Portfolio](https://prathameshlonare.me) · [GitHub](https://github.com/prathameshlonare) · [LinkedIn](https://www.linkedin.com/in/prathamesh-lonare21/))  
**College App Team:** Swapnil Kumbhare, Mohak Talodhikar, Suyog Madavi (original RCERT voting app) · **License:** [MIT](LICENSE.txt)
