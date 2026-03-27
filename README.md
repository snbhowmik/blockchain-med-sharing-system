<p align="center">
  <h1 align="center">🏥 C.A.R.E. — IoMT Edge Platform</h1>
  <p align="center">
    <b>C</b>onnected · <b>A</b>uditable · <b>R</b>esilient · <b>E</b>ncrypted<br/>
    <i>Blockchain-powered, IPFS-backed healthcare data platform with dual-portal architecture</i>
  </p>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Blockchain-Ethereum_(Ganache)-3C3C3D?style=flat-square&logo=ethereum" />
  <img src="https://img.shields.io/badge/Storage-IPFS_(MFS)-65C2CB?style=flat-square&logo=ipfs" />
  <img src="https://img.shields.io/badge/Encryption-AES--256--GCM-4CAF50?style=flat-square&logo=letsencrypt" />
  <img src="https://img.shields.io/badge/Sensor-AD8232_ECG-FF6B6B?style=flat-square" />
  <img src="https://img.shields.io/badge/Frontend-React_%2B_Next.js-61DAFB?style=flat-square&logo=react" />
</p>

---

## What is C.A.R.E.?

C.A.R.E. is a **decentralized healthcare IoT platform** that captures real-time patient vitals from medical sensors, **encrypts** the data, stores it on **IPFS**, and anchors cryptographic proofs on the **Ethereum blockchain**. Patients control who can view their data through an on-chain access control system.

### The Core Flow

```
 Arduino ECG Sensor
        │
        ▼  UART Serial (115200 baud)
 ┌──────────────────────────┐
 │   🏥 Hospital Portal     │
 │   (IoMT Edge Dashboard)  │
 │                          │
 │  1. Read vitals (BPM)    │
 │  2. AES-256-GCM encrypt  │
 │  3. Upload → IPFS        │
 │  4. SHA-256 hash → Chain │
 │  5. Send key → Key DB    │
 └──────────┬───────────────┘
            │
    ┌───────┴───────┐
    ▼               ▼
 ┌──────┐    ┌───────────┐
 │ IPFS │    │ Ethereum  │
 │ Node │    │ Blockchain│
 └──┬───┘    └─────┬─────┘
    │              │
    ▼              ▼
 ┌──────────────────────────┐
 │   👤 Patient Portal      │
 │   (Next.js Dashboard)    │
 │                          │
 │  1. Login (wallet-based) │
 │  2. Fetch keys from DB   │
 │  3. Retrieve from IPFS   │
 │  4. AES-256-GCM decrypt  │
 │  5. View records         │
 │  6. Grant/Revoke access  │
 └──────────────────────────┘
```

---

## Architecture

```mermaid
flowchart LR
    subgraph HARDWARE["⚡ Hardware Layer"]
        A1[AD8232 ECG Module]
        A2[Arduino Uno/Nano]
        A1 --> A2
    end

    subgraph HOSPITAL["🏥 Hospital Portal — React/Vite"]
        H1[Web Serial API]
        H2[AES-256-GCM Encrypt]
        H3[IPFS MFS Upload]
        H4[Key Registration]
        H1 --> H2 --> H3
        H2 --> H4
    end

    subgraph INFRA["☁️ Infrastructure"]
        I1[(IPFS Node)]
        I2[Ethereum Blockchain]
        I3[(Key Database)]
    end

    subgraph PATIENT["👤 Patient Portal — Next.js"]
        P1[Wallet Login]
        P2[Fetch Decrypt Keys]
        P3[Retrieve & Decrypt]
        P4[Grant/Revoke Access]
        P1 --> P2 --> P3
        P1 --> P4
    end

    subgraph DOCTOR["🩺 Doctor Dashboard — Streamlit"]
        D1[View Vitals]
        D2[Verify Blockchain Hash]
    end

    A2 -->|UART| H1
    H3 --> I1
    H4 --> I3
    H3 -->|SHA-256 hash| I2
    P2 --> I3
    P3 --> I1
    P4 --> I2
    D1 --> I2
    D2 --> I2
```

---

## Dual-Portal System

### 🏥 Hospital Portal (`IoMT-Edge/` root)

The hospital-side application that captures, encrypts, and stores patient data.

| Step | Action | Technical Detail |
|------|--------|-----------------|
| 1 | **Capture** | Read ECG via Web Serial API at 250Hz from AD8232 |
| 2 | **Encrypt** | Generate AES-256-GCM key → encrypt CSV data → prepend IV |
| 3 | **Upload** | Write encrypted blob to IPFS MFS at `/openemr/patients/{wallet}/` |
| 4 | **Anchor** | Compute `SHA-256(bpm-timestamp)` → write hash to blockchain via `addRecord()` |
| 5 | **Share Key** | POST `{walletAddress, ipfsCid, aesKeyHex}` to Patient Portal Key DB |

### 👤 Patient Portal (`care-x/patient-dashboard-app/`)

The patient-side application where patients view and control access to their data.

| Step | Action | Technical Detail |
|------|--------|-----------------|
| 1 | **Login** | Email + password → resolves to Ethereum wallet + private key |
| 2 | **View Records** | Fetch on-chain records via `ethers.js` calling `getRecords(myAddress)` |
| 3 | **Verify** | Compare stored hash vs recomputed `SHA-256` to detect tampering |
| 4 | **Decrypt** | Fetch AES key from Key DB → retrieve encrypted file from IPFS → decrypt |
| 5 | **Grant Access** | Call `grantDataAccess(doctorAddress)` on-chain |
| 6 | **Revoke Access** | Call `revokeDataAccess(doctorAddress)` on-chain |

---

## Smart Contract — `HealthRecord.sol`

The Solidity contract enforces **who can write** records and **who can view** them, entirely on-chain.

### Data Structures

```solidity
struct Record {
    string  ipfsHash;     // SHA-256 integrity proof
    uint256 timestamp;    // Block timestamp
    bool    isCritical;   // Alert flag
    address deviceId;     // Writer's address
}

mapping(address => Record[])                  patientRecords;    // Patient → Records
mapping(address => mapping(address => bool))  authorizedDevices; // Write ACL
mapping(address => mapping(address => bool))  dataAccessList;    // View ACL
```

### Algorithm — Record Creation

```
ALGORITHM: CreateRecord(patient, ipfsHash, isCritical)
─────────────────────────────────────────────────────
INPUT:  patient address, IPFS hash string, critical flag
OUTPUT: Record stored on-chain, event emitted

1. CHECK sender == patient OR authorizedDevices[patient][sender] == true
   └─ If false → REVERT "Not authorized"

2. CREATE Record {
       ipfsHash:  ipfsHash,
       timestamp: block.timestamp,
       isCritical: isCritical,
       deviceId:  msg.sender
   }

3. APPEND Record to patientRecords[patient]

4. EMIT RecordAdded(patient, ipfsHash, isCritical, timestamp)
```

### Algorithm — Access Control

```
ALGORITHM: GrantDataAccess(doctor)
──────────────────────────────────
CALLER: Patient (msg.sender)

1. SET dataAccessList[msg.sender][doctor] = true
2. EMIT DataShared(msg.sender, doctor)

─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─

ALGORITHM: RevokeDataAccess(doctor)
───────────────────────────────────
CALLER: Patient (msg.sender)

1. SET dataAccessList[msg.sender][doctor] = false
2. EMIT DataUnshared(msg.sender, doctor)
```

### Algorithm — Secure Record Retrieval

```
ALGORITHM: GetRecords(patient)
──────────────────────────────
CALLER: Any address (msg.sender)

1. CHECK msg.sender == patient OR dataAccessList[patient][msg.sender] == true
   └─ If false → REVERT "Access Denied"

2. RETURN patientRecords[patient]
```

### Algorithm — Device Authorization

```
ALGORITHM: AuthorizeDevice(device)
──────────────────────────────────
CALLER: Patient (msg.sender)

1. SET authorizedDevices[msg.sender][device] = true
2. EMIT AccessGranted(msg.sender, device)

─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─

ALGORITHM: RevokeDevice(device)
───────────────────────────────
CALLER: Patient (msg.sender)

1. SET authorizedDevices[msg.sender][device] = false
2. EMIT AccessRevoked(msg.sender, device)
```

---

## End-to-End Data Flow

```mermaid
sequenceDiagram
    participant S as AD8232 Sensor
    participant H as Hospital Portal
    participant IPFS as IPFS Node
    participant BC as Blockchain
    participant KDB as Key Database
    participant P as Patient Portal
    participant D as Doctor Dashboard

    S->>H: ECG readings (UART 250Hz)
    H->>H: Buffer readings, generate AES-256-GCM key
    H->>H: Encrypt CSV → .enc blob
    H->>IPFS: Upload encrypted blob → get CID
    H->>H: SHA-256(bpm-timestamp) → integrity hash
    H->>BC: addRecord(patient, hash, isCritical)
    H->>KDB: POST {wallet, CID, aesKeyHex}
    
    Note over P: Patient logs in with wallet credentials
    P->>BC: getRecords(myAddress) → list of hashes
    P->>KDB: GET keys for myCIDs
    P->>IPFS: Fetch encrypted blob by CID
    P->>P: Decrypt with AES key → view CSV data
    
    Note over P: Patient grants doctor access
    P->>BC: grantDataAccess(doctorAddress)
    
    D->>BC: getRecords(patientAddress) → ✅ or ❌
    D->>D: Recompute SHA-256 → verify integrity
```

---

## Security Model

| Property | Mechanism |
|----------|-----------|
| **Confidentiality** | AES-256-GCM encryption at rest; unique key per upload |
| **Integrity** | SHA-256 hash anchored on immutable blockchain |
| **Access Control** | Solidity mappings: `authorizedDevices` (write) + `dataAccessList` (view) |
| **Patient Consent** | Only patient can call `grantDataAccess()` / `revokeDataAccess()` |
| **Privacy** | Fresh session Ethereum wallet per vitals record |
| **Audit Trail** | All events (`RecordAdded`, `DataShared`, `DataUnshared`) logged on-chain |
| **Tamper Detection** | Client-side hash re-computation vs stored blockchain hash |
| **Key Isolation** | Decryption keys stored in separate Key DB, not on IPFS or blockchain |

---

## Project Structure

```
IoMT-Edge/
├── hospital-portal/              # 🏥 Hospital Portal (Vite + React)
│   ├── src/
│   │   ├── app/App.tsx           # Main ECG dashboard
│   │   └── components/
│   │       ├── use-serial.ts     # Web Serial API hook
│   │       └── use-ipfs.ts       # IPFS upload + AES encryption
│   └── package.json
│
├── patient-portal/               # 👤 Patient Portal (Next.js)
│   ├── app/page.tsx              # Login page & Auth
│   ├── app/dashboard/page.tsx    # Wallet-based view & grant/revoke
│   ├── lib/auth-context.tsx
│   └── config/auth-config.ts
│
├── emr-backend/                  # ⚙️ EMR API (FastAPI)
│   ├── main_router.py            # REST endpoints 
│   ├── crud.py                   # DB ops + fresh wallet generation
│   └── blockchain_utils.py       # Web3 integration
│
├── emr-frontend/                 # 🏥 Hospital Reference App (React)
│   └── src/components/Dashboard.jsx
│
├── doctor-dashboard/             # 🩺 Doctor Streamlit App
│   └── app.py
│
├── blockchain/                   # 🔗 Smart Contracts
│   ├── HealthContract.sol        # Core Trust Layer
│   └── deploy_contract.py        # Deploy script (Ganache)
│
├── gateway/                      # 🔌 Hardware Gateway Script
│   └── service.py                # Serial → IPFS → Blockchain pipeline
│
├── ad8232_ecg_monitor/           # ⚡ Arduino firmware
│   └── ad8232_ecg_monitor.ino    # 250Hz ECG sampling
│
├── run.sh                        # Master start script
└── .env.example                  # Environment configuration
```

---

## Hardware — Arduino Pin Connections

### AD8232 ECG Module → Arduino

| AD8232 Pin | Arduino Pin | Description |
|-----------|-------------|-------------|
| `GND` | `GND` | Ground |
| `3.3V` | `3.3V` | Power supply |
| `OUTPUT` | `A0` | Analog ECG signal |
| `LO+` | `D10` | Leads-off detection (+) |
| `LO-` | `D11` | Leads-off detection (-) |
| `SDN` | — | Not connected (active high shutdown) |

### Lead Placement (3-Lead)

| Lead | Color | Placement |
|------|-------|-----------|
| **RA** | 🔴 Red | Right arm / right clavicle |
| **LA** | 🟡 Yellow | Left arm / left clavicle |
| **RL** | 🟢 Green | Right leg / lower right abdomen (reference) |

---

## Environment Variables (.env)

Duplicate `.env.example` to `.env` in the root folder. You will need **Ganache** (a local Ethereum blockchain) to fill these in:

| Variable | Description |
|----------|-------------|
| `BLOCKCHAIN_URL` | Your local Ganache RPC endpoint (e.g. `http://127.0.0.1:7545`) |
| `HOSPITAL_PUBLIC_KEY` | Deployer wallet address (usually the 1st Ganache account) |
| `HOSPITAL_PRIVATE_KEY` | Deployer private key |
| `PATIENT_PUBLIC_KEY` | Mock patient wallet address (usually the 2nd Ganache account) |
| `PATIENT_PRIVATE_KEY` | Mock patient private key |
| `CONTRACT_ADDRESS` | Auto-populated when you run `deploy_contract.py` |

---

## Getting Started

### Prerequisites

- **Node.js** v18+ & **npm**
- **Python** 3.8+ & **pip**
- **Ganache** (local Ethereum blockchain)
- **IPFS Desktop** or `kubo` daemon
- **Google Chrome/Edge** (for Web Serial API)

### 1. Environment Setup

```bash
# Clone and setup
cd IoMT-Edge
cp .env.example .env
# Edit .env with your Ganache accounts
```

### 2. Deploy Smart Contract

```bash
cd blockchain
python3 -m venv venv && source venv/bin/activate
pip install -r requirements.txt
python3 compile.py
python3 deploy_contract.py
cd ..
```

### 3. Start the System

```bash
# Option A: All-in-one (Hospital side)
./run.sh

# Option B: Individual components
cd emr-backend && uvicorn main:app --reload --port 8000
cd emr-frontend && npm run dev
streamlit run doctor-dashboard/app.py
```

### 4. Start Patient Portal

```bash
# Open a new terminal
cd patient-portal
npm install
npm run dev
# → http://localhost:3000
```

### 5. Start Hospital ECG Dashboard

```bash
# Open a new terminal
cd hospital-portal
npm install
npm run dev
# → http://localhost:5173
# Connect Arduino via USB → click "Connect" → select serial port
```

### Service Ports

| Service | Sub-directory | URL |
|---------|---------------|-----|
| Hospital ECG Portal | `hospital-portal/` | `http://localhost:5173` |
| Patient Portal | `patient-portal/` | `http://localhost:3000` |
| Doctor Dashboard | `doctor-dashboard/` | `http://localhost:8501` |
| EMR Backend API | `emr-backend/` | `http://localhost:8000` |
| EMR Frontend Demo | `emr-frontend/` | `http://localhost:5174` |
| Ganache RPC | N/A | `http://127.0.0.1:7545` |

---

## Demo Credentials

### Patient Portal Login

| Email | Password | Role |
|-------|----------|------|
| `patient@care.x` | `password123` | Patient Zero |
| `aarav@care.x` | `pass123` | Aarav Sharma |
| `priya@care.x` | `pass123` | Priya Patel |

---

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Sensor | AD8232 ECG + Arduino (C++) |
| Hospital Frontend | React 18 + Vite + TailwindCSS |
| Patient Frontend | Next.js + TailwindCSS + ethers.js |
| Doctor Dashboard | Streamlit + pandas |
| Backend API | FastAPI + SQLAlchemy + SQLite |
| Blockchain | Solidity 0.8.x + Web3.py + Ganache |
| Storage | IPFS (MFS) + AES-256-GCM encryption |
| Serial | Web Serial API (browser-native) |

---


