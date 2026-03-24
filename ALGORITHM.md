# Smart Contract Algorithm — `HealthRecord.sol`

> Complete algorithmic specification of the C.A.R.E. blockchain layer

---

## 1. System Overview

The `HealthRecord` smart contract is the **trust anchor** of the C.A.R.E. system. It does **not** store actual medical data — it stores **cryptographic hashes** (integrity proofs) and manages **access control** (who can write/view records).

```
┌─────────────────────────────────────────────────┐
│              HealthRecord Contract              │
│                                                 │
│  ┌────────────────┐  ┌────────────────────────┐ │
│  │ patientRecords │  │ authorizedDevices (ACL) │ │
│  │ mapping        │  │ mapping                │ │
│  │ patient → []   │  │ patient → device → T/F │ │
│  └────────────────┘  └────────────────────────┘ │
│                                                 │
│  ┌────────────────────────┐                     │
│  │ dataAccessList (ACL)   │                     │
│  │ mapping                │                     │
│  │ patient → viewer → T/F │                     │
│  └────────────────────────┘                     │
│                                                 │
│  Functions:                                     │
│   authorizeDevice()  — Write permission grant   │
│   revokeDevice()     — Write permission revoke  │
│   grantDataAccess()  — View permission grant    │
│   revokeDataAccess() — View permission revoke   │
│   addRecord()        — Protected record write   │
│   getRecords()       — Protected record read    │
└─────────────────────────────────────────────────┘
```

---

## 2. Data Structures

### Record

```
Record {
    ipfsHash   : string    // SHA-256 hash of the original data
    timestamp  : uint256   // Block timestamp (auto-set by EVM)
    isCritical : bool      // True if vitals exceeded threshold
    deviceId   : address   // Ethereum address of the writer
}
```

### Storage Mappings

| Mapping | Key → Value | Purpose |
|---------|------------|---------|
| `patientRecords` | `address → Record[]` | Stores all records for a patient |
| `authorizedDevices` | `address → (address → bool)` | Write permission: which devices can add records for a patient |
| `dataAccessList` | `address → (address → bool)` | View permission: which doctors/viewers can read records of a patient |

### Events

| Event | Parameters | Trigger |
|-------|-----------|---------|
| `RecordAdded` | patient, ipfsHash, isCritical, timestamp | New record written |
| `AccessGranted` | patient, device | Write access granted |
| `AccessRevoked` | patient, device | Write access revoked |
| `DataShared` | patient, doctor | View access granted |
| `DataUnshared` | patient, doctor | View access revoked |

---

## 3. Algorithm — Authorize Device (Write Permission)

**Purpose:** Patient grants a gateway device the permission to write records on their behalf.

```
FUNCTION authorizeDevice(device_address)
───────────────────────────────────────
CALLER = msg.sender (must be the patient themselves)

  1.  authorizedDevices[CALLER][device_address] ← TRUE

  2.  EMIT AccessGranted(CALLER, device_address)

  3.  RETURN ✓
```

```mermaid
flowchart TD
    A[Patient calls authorizeDevice] --> B["Set authorizedDevices[patient][device] = true"]
    B --> C[Emit AccessGranted event]
    C --> D[Device can now write records for this patient]
```

### Revoke Device

```
FUNCTION revokeDevice(device_address)
─────────────────────────────────────
CALLER = msg.sender (patient)

  1.  authorizedDevices[CALLER][device_address] ← FALSE

  2.  EMIT AccessRevoked(CALLER, device_address)

  3.  RETURN ✓
```

---

## 4. Algorithm — Add Record (Protected Write)

**Purpose:** A device writes a new health record (hash) to a patient's on-chain history.

```
FUNCTION addRecord(patient_address, ipfs_hash, is_critical)
───────────────────────────────────────────────────────────
CALLER = msg.sender

  1.  // ACCESS CHECK
      IF CALLER ≠ patient_address
         AND authorizedDevices[patient_address][CALLER] = FALSE
      THEN
         REVERT "Not authorized to add records for this patient"
      END IF

  2.  // CREATE RECORD
      record ← Record {
          ipfsHash:   ipfs_hash,
          timestamp:  block.timestamp,    // Set by the EVM
          isCritical: is_critical,
          deviceId:   CALLER
      }

  3.  // STORE
      APPEND record TO patientRecords[patient_address]

  4.  // LOG EVENT
      EMIT RecordAdded(patient_address, ipfs_hash, is_critical, block.timestamp)

  5.  RETURN ✓
```

```mermaid
flowchart TD
    A["addRecord(patient, hash, critical)"] --> B{Is sender == patient<br/>OR authorized device?}
    B -->|No| C[REVERT: Not authorized]
    B -->|Yes| D[Create Record struct]
    D --> E["Append to patientRecords[patient]"]
    E --> F[Emit RecordAdded event]
    F --> G[✅ Record stored on-chain]
```

### Hash Generation (Off-Chain — Gateway/Hospital)

The hash is computed **off-chain** before calling `addRecord()`:

```
FUNCTION computeIntegrityHash(bpm, timestamp)
─────────────────────────────────────────────
  1.  payload ← CONCAT(bpm, "-", timestamp)
      // Example: "78-1711276800"

  2.  hash ← SHA-256(payload)
      // Example: "a3f2b8c9d1e4..."

  3.  RETURN hash    // This becomes the ipfs_hash argument
```

---

## 5. Algorithm — Grant Data Access (View Permission)

**Purpose:** Patient grants a doctor/viewer the ability to read their records.

```
FUNCTION grantDataAccess(doctor_address)
────────────────────────────────────────
CALLER = msg.sender (patient)

  1.  dataAccessList[CALLER][doctor_address] ← TRUE

  2.  EMIT DataShared(CALLER, doctor_address)

  3.  RETURN ✓
```

```mermaid
flowchart TD
    A[Patient calls grantDataAccess] --> B["Set dataAccessList[patient][doctor] = true"]
    B --> C[Emit DataShared event]
    C --> D[Doctor can now call getRecords for this patient]
```

### Revoke Data Access

```
FUNCTION revokeDataAccess(doctor_address)
─────────────────────────────────────────
CALLER = msg.sender (patient)

  1.  dataAccessList[CALLER][doctor_address] ← FALSE

  2.  EMIT DataUnshared(CALLER, doctor_address)

  3.  RETURN ✓
```

---

## 6. Algorithm — Get Records (Protected Read)

**Purpose:** Retrieve all health records for a patient. Only the patient themselves or an authorized viewer can call this.

```
FUNCTION getRecords(patient_address) → Record[]
────────────────────────────────────────────────
CALLER = msg.sender

  1.  // ACCESS CHECK
      IF CALLER ≠ patient_address
         AND dataAccessList[patient_address][CALLER] = FALSE
      THEN
         REVERT "Access Denied: You do not have permission to view this patient's records."
      END IF

  2.  RETURN patientRecords[patient_address]
```

```mermaid
flowchart TD
    A["getRecords(patient)"] --> B{Is sender == patient<br/>OR in dataAccessList?}
    B -->|No| C["REVERT: Access Denied ⛔"]
    B -->|Yes| D["Return patientRecords[patient]"]
    D --> E["✅ Array of Record structs"]
```

---

## 7. End-to-End Encryption Algorithm

The smart contract does **not** handle encryption itself. Encryption happens off-chain in the Hospital Portal. Here is the full pipeline:

```
ALGORITHM: Hospital_Upload(ecg_readings, patient_wallet)
─────────────────────────────────────────────────────────

  // STEP 1: Serialize
  csv_data ← serialize_to_csv(ecg_readings)
  // "timestamp,value,leadOff\n1711276800,512,0\n..."

  // STEP 2: Generate Encryption Key
  aes_key ← AES-256-GCM.generateKey()
  iv ← random(12 bytes)

  // STEP 3: Encrypt
  ciphertext ← AES-256-GCM.encrypt(csv_data, aes_key, iv)
  encrypted_blob ← CONCAT(iv, ciphertext)   // IV prepended

  // STEP 4: Upload to IPFS
  ipfs_path ← "/openemr/patients/{patient_wallet}/{filename}.csv.enc"
  cid ← IPFS.MFS.write(ipfs_path, encrypted_blob)

  // STEP 5: Compute Integrity Hash
  last_reading ← ecg_readings[-1]
  payload ← "{bpm}-{timestamp}"
  hash ← SHA-256(payload)

  // STEP 6: Anchor on Blockchain
  HealthRecord.addRecord(patient_wallet, hash, is_critical)

  // STEP 7: Register Decryption Key
  KeyDB.POST({
      walletAddress: patient_wallet,
      ipfsCid:       cid,
      aesKeyHex:     hex(aes_key),
      dataType:      "ECG_CSV"
  })
```

```
ALGORITHM: Patient_View(patient_wallet, patient_private_key)
────────────────────────────────────────────────────────────

  // STEP 1: Authenticate
  wallet ← derive_wallet(patient_private_key)
  ASSERT wallet.address == patient_wallet

  // STEP 2: Fetch On-Chain Records
  contract ← ethers.Contract(CONTRACT_ADDRESS, ABI, wallet)
  records ← contract.getRecords(patient_wallet)
  // Returns: [{ipfsHash, timestamp, isCritical, deviceId}, ...]

  // STEP 3: For each record, verify integrity
  FOR record IN records:
      stored_hash ← record.ipfsHash
      recomputed  ← SHA-256("{bpm}-{timestamp}")
      IF stored_hash ≠ recomputed:
          FLAG "⚠️ TAMPER DETECTED"

  // STEP 4: Fetch Decryption Key
  key_entry ← KeyDB.GET(patient_wallet, cid)
  aes_key ← hex_decode(key_entry.aesKeyHex)

  // STEP 5: Retrieve & Decrypt
  encrypted_blob ← IPFS.cat(cid)
  iv         ← encrypted_blob[0:12]
  ciphertext ← encrypted_blob[12:]
  csv_data   ← AES-256-GCM.decrypt(ciphertext, aes_key, iv)

  // STEP 6: Display
  RENDER csv_data as table/chart
```

---

## 8. Access Control Matrix

```mermaid
flowchart LR
    subgraph WRITE["Write Permission"]
        W1["Patient themselves"]
        W2["Authorized devices<br/>(via authorizeDevice)"]
    end

    subgraph READ["Read Permission"]
        R1["Patient themselves"]
        R2["Authorized viewers<br/>(via grantDataAccess)"]
    end

    subgraph ADMIN["Permission Management"]
        A1["Only Patient can:<br/>• authorizeDevice()<br/>• revokeDevice()<br/>• grantDataAccess()<br/>• revokeDataAccess()"]
    end
```

| Action | Who Can Do It | On-Chain Gate |
|--------|--------------|---------------|
| Add a record | Patient OR authorized device | `onlyAuthorized` modifier |
| View records | Patient OR authorized viewer | `require()` in `getRecords()` |
| Grant write access | Patient only | `authorizeDevice()` |
| Revoke write access | Patient only | `revokeDevice()` |
| Grant view access | Patient only | `grantDataAccess()` |
| Revoke view access | Patient only | `revokeDataAccess()` |

---

## 9. Gas Cost Estimates (Ganache)

| Operation | Estimated Gas | Notes |
|-----------|-------------|-------|
| `authorizeDevice()` | ~45,000 | One-time setup |
| `addRecord()` | ~80,000–120,000 | Per record (varies with hash length) |
| `grantDataAccess()` | ~45,000 | Per doctor |
| `revokeDataAccess()` | ~25,000 | Storage slot reset |
| `getRecords()` | 0 (view) | Free — read-only call |

---

## 10. Event Reconstruction (Patient Portal)

The Patient Portal reconstructs the **current access list** by replaying blockchain events:

```
ALGORITHM: ReconstructAccessList(patient_address)
─────────────────────────────────────────────────
  1.  granted_events ← queryFilter(DataShared, patient=patient_address)
  2.  revoked_events ← queryFilter(DataUnshared, patient=patient_address)

  3.  access_map ← {}  // doctor → {blockNumber, isActive}

  4.  FOR event IN granted_events:
        doctor ← event.args[1]
        IF event.blockNumber > access_map[doctor].blockNumber:
            access_map[doctor] ← {blockNumber, active: TRUE}

  5.  FOR event IN revoked_events:
        doctor ← event.args[1]
        IF event.blockNumber > access_map[doctor].blockNumber:
            access_map[doctor] ← {blockNumber, active: FALSE}

  6.  active_list ← [doctor FOR (doctor, state) IN access_map IF state.active]

  7.  RETURN active_list
```

This ensures the portal always shows the **latest state** of who has access, even after multiple grant/revoke cycles.
