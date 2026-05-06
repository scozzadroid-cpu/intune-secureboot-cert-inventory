# Intune – Secure Boot Certificate Inventory (KB5025885)

Pacchetto di Intune Remediations per fare l'inventario centralizzato dello stato del rollout certificati Secure Boot 2023 su flotte Windows 11 gestite via Intune.

---

## Contesto

Microsoft sta rilasciando un aggiornamento della catena di certificati Secure Boot (KB5025885) che sostituisce la CA 2011 con la CA 2023. Il rollout avviene in più fasi tramite Windows Update e richiede due prerequisiti:

1. **Firmware OEM aggiornato** con la KEK CA 2023 già presente – senza questa il sistema operativo non riesce a scrivere il certificato nel DB UEFI e genera l'Event ID 1795
2. **Policy Intune abilitata** tramite Settings Catalog per fare opt-in al rollout

---

## Script inclusi

| File | Scopo |
|---|---|
| `Detect-SecureBootCertInventory.ps1` | Raccoglie l'inventario e lo invia a Intune come output JSON |
| `Remediate-SecureBootCertInventory.ps1` | No-op intenzionale – modalità solo monitoraggio |

---

## Dati raccolti per device

| Campo | Descrizione |
|---|---|
| `host` | Nome computer |
| `oem` | Produttore OEM |
| `model` | Modello |
| `bios` | Data firmware (yyyyMMdd) |
| `build` | Build Windows |
| `sb` | Secure Boot attivo (true/false) |
| `tpm` | Versione TPM |
| `avUpd` | Valore hex AvailableUpdates (KB5025885 tracker) |
| `bl` | Stato BitLocker su C: |
| `rk` | Recovery key presente (present/missing) |
| `ev1795` | Occorrenze Event ID 1795 negli ultimi 30 giorni |
| `issues` | Elenco problemi rilevati separati da virgola |

### Valori del campo `issues`

| Codice | Significato |
|---|---|
| `SB_DISABLED` | Secure Boot disabilitato – prerequisito bloccante |
| `NO_TPM` | TPM non rilevato |
| `NO_AVUPD_KEY` | Chiave registry AvailableUpdates assente – firmware troppo vecchio o WU mai contattato |
| `EVT1795_OEM_KEK` | OEM KEK CA 2023 mancante nel firmware – il cert update è bloccato |
| `BL_NOKEY` | Nessuna recovery key trovata su C: |

---

## Deploy in Intune

### 1. Crea il pacchetto Remediations

Vai su `Devices > Manage devices > Scripts and remediations > Create script package`

| Impostazione | Valore |
|---|---|
| Detection script | `Detect-SecureBootCertInventory.ps1` |
| Remediation script | `Remediate-SecureBootCertInventory.ps1` |
| Run as | SYSTEM |
| 64-bit PowerShell | **Yes** (obbligatorio) |
| Enforce script signature | No |
| Schedule | Every 1 day |

### 2. Leggere l'output per device

Dopo il primo ciclo: `Device Status > [nome device] > Pre-remediation detection output`

Per l'export completo della flotta: pulsante **Export** nella colonna Device Status – genera un CSV con tutti i campi incluso il JSON di output.

---

## Policy Settings Catalog (prerequisito per il rollout automatico)

Vai su `Devices > Configuration > Create > New Policy > Windows 10 and later > Settings Catalog`

Categoria **Secure Boot**, aggiungi queste due voci:

### Enable Secure Boot Certificate Updates
`Enabled`

Sblocca il meccanismo di scrittura. Senza questa impostazione Windows Update non tenta mai di aggiornare i certificati nel DB UEFI, indipendentemente dallo stato del firmware.

### Configure Microsoft Update Managed Opt In
`Enabled` – valore `0x5944`

Fa opt-in esplicito al rollout Microsoft. Il valore `0x5944` è quello documentato nella KB5025885. Qualsiasi valore diverso da zero è tecnicamente sufficiente, ma usare quello documentato è la scelta corretta.

> Le due policy devono essere presenti entrambe. La prima senza la seconda lascia il device in attesa dell'opt-in e il rollout non parte.

---

## Prerequisito firmware OEM

Il firmware deve contenere la **KEK CA 2023** prima che Windows Update possa scrivere qualsiasi cosa nel DB UEFI. Senza aggiornamento firmware, anche con la policy attiva, il processo si blocca con Event ID 1795.

| OEM | Strumento consigliato |
|---|---|
| Lenovo | Lenovo Commercial Vantage (Win32 app via Intune) |
| Dell | Dell Command Update Universal |
| HP | HP Image Assistant via HPCMSL |

Se `ev1795 > 0` nell'output, il firmware non è ancora aggiornato – priorità massima prima di qualsiasi altra azione.

---

## Strategia di rollout consigliata

```
1. Deploy Remediations (inventario)
         |
         v
2. Analisi output: separa device con ev1795 > 0
         |
    _____|______
    |           |
ev1795=0    ev1795>0
    |           |
    v           v
3. Deploy    Aggiorna
   policy    firmware OEM
   Settings  (gruppo Intune
   Catalog   dedicato)
    |           |
    |           v
    |       Ri-verifica
    |       ev1795=0
    |___________|
         |
         v
4. Verifica avUpd != 0x0000
   su tutta la flotta
         |
         v
5. (Fase successiva)
   Valutare revoca CA 2011
   solo dopo validazione
   boot media aggiornati
```

> **Non revocare la CA 2011** (AvailableUpdates bit 0x80) finché tutti i boot media di emergenza, USB di recovery e immagini WinPE non sono aggiornati alla CA 2023. I device non booterebbero piu da supporto esterno vecchio.

---

## Riferimenti

- [KB5025885 – How to manage the Windows Boot Manager revocations](https://support.microsoft.com/kb/5025885)
- [Monitoring Secure Boot certificate status with Intune remediations](https://aka.ms/SecureBootRemediation)
- [Intune Remediations documentation](https://learn.microsoft.com/intune/device-management/tools/deploy-remediations)
