# Planted defects (SPOILERS)

Counts were checked with the SQL below against a MySQL 8.0 load of
`scripts/seed.py` (seed 20261201). Data cut-off: 2026-12-01 00:00.

## 1. Duplicate customers: 37 extra rows (37 pairs)
Same person with a new customer_id. Email differs only in case; phone and postcode
are reformatted; some names are upper-cased or double-spaced.
76 shipments were moved to the duplicate ids.
Example pairs (original, duplicate): (926, 2001), (1158, 2002), (946, 2003), (524, 2004), (533, 2005), ...

```sql
SELECT d.customer_id FROM customers d JOIN customers o
  ON o.email = d.email AND o.customer_id < d.customer_id;
```

## 2. Orphan shipments: 23 rows
`customer_id` matches no customer. Examples (shipment_id): 41, 976, 1249, 1911, 3321, 4159, 4904, 5025, 5413, 5657, ...

```sql
SELECT s.shipment_id FROM shipments s
  LEFT JOIN customers c USING (customer_id) WHERE c.customer_id IS NULL;
```

## 3. Orphan tracking events: 58 rows (15 missing shipments)
`shipment_id` matches no shipment.

```sql
SELECT COUNT(*), COUNT(DISTINCT e.shipment_id) FROM shipment_events e
  LEFT JOIN shipments s USING (shipment_id) WHERE s.shipment_id IS NULL;
```

## 4. DELIVERED with no delivered_date: 64 rows
The DELIVERED event and carrier export still hold the date.
Examples: 168, 637, 702, 879, 1282, 1403, 1461, 1695, 1736, 1832, ...

```sql
SELECT shipment_id FROM shipments
  WHERE status = 'DELIVERED' AND delivered_date IS NULL;
```

## 5. delivered_date before created date: 31 rows
The carrier export repeats the same wrong date; the DELIVERED event is correct.
Examples: 390, 905, 2212, 2882, 3626, 4033, 4889, 6183, 6509, 6626, ...

```sql
SELECT shipment_id FROM shipments
  WHERE delivered_date < DATE(created_at);
```

## 6. shipments vs carrier_export delivery date conflict: 143 shipments
697 export rows across all runs. The export is wrong; shipments agrees
with the DELIVERED event. Rows where one side is NULL are not counted here.
Examples: 583, 984, 1002, 1068, 1083, 1098, 1254, 1354, 1887, 1989, ...

```sql
SELECT s.shipment_id FROM shipments s JOIN carrier_export c ON c.shipment_id = s.shipment_id AND c.loaded_at = (SELECT MAX(loaded_at) FROM carrier_export)
  WHERE s.delivered_date <> c.carrier_delivered_date;
```

## 7. Stale carrier export
5 runs exist (21 Nov to 25 Nov 2026, 02:15). The latest tracking
event is 30 Nov 2026, so the feed is about 5 days behind the cut-off.

| Run | Rows |
|---|---|
| 2026-11-21 02:15 | 18901 |
| 2026-11-22 02:15 | 19015 |
| 2026-11-23 02:15 | 19132 |
| 2026-11-24 02:15 | 19249 |
| 2026-11-25 02:15 | 19350 |

Against the latest run:
- shipments absent from it: 650
- DELIVERED in shipments but not in the export: 233
- any status difference (includes the line above): 266

```sql
SELECT COUNT(*) FROM shipments s LEFT JOIN carrier_export c
  ON c.shipment_id = s.shipment_id AND c.loaded_at = (SELECT MAX(loaded_at) FROM carrier_export)
  WHERE c.shipment_id IS NULL;
```

```sql
SELECT COUNT(*) FROM shipments s JOIN carrier_export c ON c.shipment_id = s.shipment_id AND c.loaded_at = (SELECT MAX(loaded_at) FROM carrier_export)
  WHERE s.status = 'DELIVERED' AND c.carrier_status <> 'DELIVERED';
```

## 8. Compensation payments repeated by an import retry: 26 extra rows
Same shipment, exception, amount and paid_at; batch id ends `-R1`.
Overpaid in total: GBP 1165.37.

```sql
SELECT exception_id FROM compensation_payments
  GROUP BY exception_id HAVING COUNT(*) > 1;
```

## 9. Inconsistent region text: 287 shipments, 74 customers
The default collation ignores case, so `GROUP BY region` hides case-only variants.
Use `region COLLATE utf8mb4_0900_bin` (or `BINARY region`). Trailing spaces count.

Shipments:

| Value | Rows |
|---|---|
| `'East Anglia'` | 6 |
| `'East Of England'` | 13 |
| `'Greater London'` | 12 |
| `'LONDON'` | 14 |
| `'London '` | 14 |
| `'MIDLANDS'` | 5 |
| `'Midlands '` | 9 |
| `'N East'` | 7 |
| `'N Ireland'` | 1 |
| `'N West'` | 10 |
| `'NI'` | 2 |
| `'North-East'` | 3 |
| `'North-West'` | 6 |
| `'NorthEast'` | 3 |
| `'NorthWest'` | 2 |
| `'S East'` | 9 |
| `'S West'` | 7 |
| `'SCOTLAND'` | 10 |
| `'Scotland '` | 7 |
| `'South-East'` | 12 |
| `'South-West'` | 4 |
| `'SouthEast'` | 13 |
| `'SouthWest'` | 3 |
| `'The Midlands'` | 10 |
| `'WALES'` | 2 |
| `'Wales '` | 3 |
| `'YORKSHIRE'` | 9 |
| `'Yorks'` | 9 |
| `'Yorkshire '` | 3 |
| `'east of england'` | 12 |
| `'london'` | 10 |
| `'midlands'` | 13 |
| `'north east'` | 3 |
| `'north west'` | 4 |
| `'northern ireland'` | 3 |
| `'scotland'` | 5 |
| `'south east'` | 10 |
| `'south west'` | 10 |
| `'wales'` | 5 |
| `'yorkshire'` | 4 |

Customers:

| Value | Rows |
|---|---|
| `'Greater London'` | 2 |
| `'LONDON'` | 2 |
| `'London '` | 2 |
| `'MIDLANDS'` | 4 |
| `'Midlands '` | 2 |
| `'N East'` | 2 |
| `'N Ireland'` | 1 |
| `'N West'` | 3 |
| `'North-West'` | 1 |
| `'NorthEast'` | 1 |
| `'NorthWest'` | 2 |
| `'S East'` | 1 |
| `'S West'` | 2 |
| `'Scotland '` | 6 |
| `'South-East'` | 2 |
| `'South-West'` | 2 |
| `'SouthEast'` | 5 |
| `'The Midlands'` | 1 |
| `'WALES'` | 1 |
| `'Wales '` | 3 |
| `'YORKSHIRE'` | 2 |
| `'Yorks'` | 2 |
| `'Yorkshire '` | 1 |
| `'east of england'` | 3 |
| `'london'` | 2 |
| `'midlands'` | 3 |
| `'north east'` | 1 |
| `'north west'` | 2 |
| `'northern ireland'` | 2 |
| `'scotland'` | 1 |
| `'south east'` | 7 |
| `'wales'` | 2 |
| `'yorkshire'` | 1 |

## 10. Missing values
- customers.email is NULL: 52 rows
- shipments.promised_date is NULL: 41 rows

```sql
SELECT customer_id FROM customers WHERE email IS NULL;
```

```sql
SELECT shipment_id FROM shipments WHERE promised_date IS NULL;
```

## Not defects
- Late deliveries (after promised_date), failed and returned parcels.
- CREATED shipments have no events, and parcels still in progress at the cut-off
  may have fewer than 3.
- NULL delivered_date on any status other than DELIVERED.
