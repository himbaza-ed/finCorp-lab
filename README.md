# FinCorp — The "Immutable and Indestructible" Pipeline

FinCorp needs a secure, auditable software supply chain and a cross-region DR plan that restores its critical database within 30 minutes.

Lab brief: [DevOps-Labs](https://github.com/AmaliTech-Training-Academy/DevOps-Labs/blob/main/Artifact%20management/FinCorp.md)

## Documentation

- [DR drill runbook](docs/dr-drill-runbook.md): back up in us-east-1, copy to us-west-2, delete the primary, restore in us-west-2 within 30 minutes, with the evidence to capture at each step.
- Each module under `modules/` has its own README.
