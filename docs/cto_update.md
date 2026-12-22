# Update to the Head of Operations: Riverbend delivery data

**Status: data is usable for the AI assistant through a trusted layer; four decisions needed from you.**

1. We tested all six delivery tables and found 10 data problems, the largest being 37 duplicate customers, £1,165.37 in compensation paid twice by an import retry, and a carrier feed that stopped on 25 November.
2. Damaged and lost parcels drive 96% of the £49,270 compensation paid since June; per shipment, damage is worst in the North East and late delivery in Northern Ireland (23.4%).
3. We have built trusted views and a read-only, masked data interface so the assistant only sees clean, flagged data and never sees customers' contact details.
4. We do not yet know why the carrier feed stopped or which system should own delivery dates, although delivery scans agree with your system in all 143 conflicts we checked.
5. **Decisions needed by [date]:** restore the carrier feed, confirm your system as the source of truth for delivery dates, approve the duplicate-customer merge, and sign off the official region list.