"""Seed the riverbend database with reproducible synthetic data.

SPOILER WARNING: this file contains the code that plants the lab's data
defects. Do not read plant_defects() if you want to find them yourself.

Usage:
    python scripts\\seed.py            load into empty tables
    python scripts\\seed.py --reset    delete existing rows first (asks to confirm)

Connection settings come from .env in the project root:
MYSQL_HOST, MYSQL_USER, MYSQL_PASSWORD, and optionally MYSQL_PORT.
"""

import argparse
import random
import sys
from datetime import datetime, time, timedelta
from decimal import Decimal
from pathlib import Path

SEED = 20261201
DATABASE = "riverbend"
ENV_FILE = Path(__file__).resolve().parent.parent / ".env"

FIRST_SHIPMENT = datetime(2026, 6, 1)
SNAPSHOT = datetime(2026, 12, 1)  # nothing in the data happens after this
EXPORT_RUNS = [datetime(2026, 11, day, 2, 15) for day in range(21, 26)]

N_CUSTOMERS = 2000
N_SHIPMENTS = 20000

COLUMNS = {
    "customers": ["customer_id", "full_name", "email", "phone", "postcode",
                  "region", "created_at"],
    "shipments": ["shipment_id", "customer_id", "region", "service_level",
                  "parcel_value", "created_at", "promised_date",
                  "delivered_date", "status"],
    "shipment_events": ["event_id", "shipment_id", "event_type", "event_time",
                        "depot"],
    "delivery_exceptions": ["exception_id", "shipment_id", "exception_type",
                            "reported_at"],
    "compensation_payments": ["payment_id", "shipment_id", "exception_id",
                              "amount", "paid_at", "import_batch_id"],
    "carrier_export": ["export_row_id", "shipment_id",
                       "carrier_delivered_date", "carrier_status", "loaded_at"],
}

REGIONS = {
    # name: (weight, postcode areas, depots)
    "London": (18, ["E", "N", "SE", "SW", "W"], ["Park Royal", "Beckton"]),
    "South East": (13, ["BN", "GU", "ME", "RG"], ["Crawley", "Reading"]),
    "South West": (8, ["BS", "EX", "PL", "TA"], ["Avonmouth", "Exeter"]),
    "East of England": (9, ["CB", "CM", "IP", "NR"], ["Peterborough"]),
    "Midlands": (13, ["B", "CV", "LE", "NG"], ["Tamworth", "Nottingham"]),
    "North West": (11, ["BL", "L", "M", "PR"], ["Warrington"]),
    "North East": (5, ["DH", "NE", "SR"], ["Washington"]),
    "Yorkshire": (9, ["BD", "HU", "LS", "S"], ["Wakefield"]),
    "Scotland": (8, ["AB", "DD", "EH", "G"], ["Bellshill"]),
    "Wales": (4, ["CF", "LL", "SA"], ["Newport"]),
    "Northern Ireland": (2, ["BT"], ["Mallusk"]),
}
HUB = "Hinckley Hub"

FIRST_NAMES = (
    "Oliver Amelia George Isla Harry Ava Noah Mia Jack Ivy Leo Lily Arthur "
    "Grace Muhammad Sophia Oscar Freya Charlie Florence Jacob Willow Thomas "
    "Rosie Alfie Evie William Poppy Henry Ella Aisha Ravi Priya Daniel Chloe "
    "Callum Niamh Rhys Megan Ewan Fiona Kofi Zara Marek Ana Liam Hannah Yusuf "
    "Imogen Tariq Gemma Declan Siobhan Owen Bethan Connor Shreya Femi Nadia"
).split()
LAST_NAMES = (
    "Smith Jones Williams Taylor Brown Davies Evans Wilson Thomas Johnson "
    "Roberts Robinson Thompson Wright Walker White Edwards Hughes Green Hall "
    "Lewis Harris Clarke Patel Jackson Wood Turner Martin Cooper Hill Ward "
    "Morris Moore Clark Lee King Baker Harrison Morgan Allen James Scott "
    "Campbell Kelly Stewart Murray Khan Begum Okafor Nowak Singh Price "
    "Bennett Griffiths Kaur Ahmed Reid Fraser Doyle Byrne"
).split()

REGION_VARIANTS = {
    "London": ["london", "LONDON", "London ", "Greater London"],
    "South East": ["south east", "SouthEast", "South-East", "S East"],
    "South West": ["south west", "SouthWest", "South-West", "S West"],
    "East of England": ["East Of England", "east of england", "East Anglia"],
    "Midlands": ["midlands", "MIDLANDS", "Midlands ", "The Midlands"],
    "North West": ["north west", "NorthWest", "North-West", "N West"],
    "North East": ["north east", "NorthEast", "North-East", "N East"],
    "Yorkshire": ["yorkshire", "YORKSHIRE", "Yorks", "Yorkshire "],
    "Scotland": ["scotland", "SCOTLAND", "Scotland "],
    "Wales": ["wales", "WALES", "Wales "],
    "Northern Ireland": ["N Ireland", "northern ireland", "NI"],
}


def days_after(moment, days, hour_from, hour_to):
    """A random time between two hours on the date `days` after `moment`."""
    start = datetime.combine(moment.date() + timedelta(days=days), time(hour_from))
    return start + timedelta(minutes=random.randrange((hour_to - hour_from) * 60))


def times_between(start, end, count):
    span = int((end - start).total_seconds())
    return sorted(start + timedelta(seconds=random.randrange(1, span))
                  for _ in range(count))


def make_customers():
    names = random.sample(
        [f"{f} {l}" for f in FIRST_NAMES for l in LAST_NAMES], N_CUSTOMERS)
    phones = random.sample(range(900000, 1000000), N_CUSTOMERS)
    region_names = list(REGIONS)
    weights = [REGIONS[r][0] for r in region_names]
    customers = []
    for i, (name, phone) in enumerate(zip(names, phones), start=1):
        region = random.choices(region_names, weights)[0]
        area = random.choice(REGIONS[region][1])
        postcode = (f"{area}{random.randint(1, 20)} {random.randint(0, 9)}"
                    f"{random.choice('ABDEFGHJLNPQRSTUWXYZ')}"
                    f"{random.choice('ABDEFGHJLNPQRSTUWXYZ')}")
        domain = random.choice(["example.com", "example.co.uk", "example.org"])
        created = datetime(2024, 1, 1) + timedelta(
            seconds=random.randrange(850 * 86400))
        customers.append({
            "customer_id": i,
            "full_name": name,
            "email": f"{name.lower().replace(' ', '.')}{i}@{domain}",
            "phone": f"07700 {phone}",
            "postcode": postcode,
            "region": region,
            "created_at": created,
        })
    return customers


def build_timeline(region, service, created):
    """Full planned life of one parcel: (outcome, [(type, time, depot), ...])."""
    outcome = random.choices(["DELIVERED", "FAILED", "RETURNED"], [92, 4, 4])[0]
    if service == "NEXT_DAY":
        lead = random.choices([1, 2], [92, 8])[0]
    else:
        lead = random.choices([2, 3, 4, 5], [45, 40, 10, 5])[0]
    local = random.choice(REGIONS[region][2])
    first_ofd = days_after(created, lead, 7, 9)

    retry = outcome == "DELIVERED" and random.random() < 0.07
    hubs = random.randint(1, 2 if retry or outcome == "RETURNED" else 3)
    depots = ([HUB, HUB] + [local])[-hubs:]
    earliest = created + timedelta(minutes=30)
    latest = first_ofd - timedelta(minutes=30)
    collected, *arrivals = times_between(earliest, latest, hubs + 1)

    events = [("COLLECTED", collected, local)]
    events += [("AT_DEPOT", t, d) for t, d in zip(arrivals, depots)]
    events.append(("OUT_FOR_DELIVERY", first_ofd, local))

    if outcome == "DELIVERED" and not retry:
        events.append(("DELIVERED", days_after(first_ofd, 0, 10, 18), local))
        return outcome, events

    events.append(("FAILED_ATTEMPT", days_after(first_ofd, 0, 10, 18), local))
    if outcome == "FAILED":
        return outcome, events

    if outcome == "RETURNED":
        events.append(("OUT_FOR_DELIVERY", days_after(first_ofd, 1, 7, 9), local))
        events.append(("FAILED_ATTEMPT", days_after(first_ofd, 1, 10, 18), local))
        events.append(("AT_DEPOT", days_after(first_ofd, 2, 9, 20), local))
    else:
        events.append(("AT_DEPOT", days_after(first_ofd, 0, 19, 23), local))
        events.append(("OUT_FOR_DELIVERY", days_after(first_ofd, 1, 7, 9), local))
        events.append(("DELIVERED", days_after(first_ofd, 1, 10, 18), local))
    return outcome, events


def state_at(shipment, moment):
    """(status, delivered_at) as the parcel stood at `moment`."""
    seen = [e for e in shipment["_timeline"] if e[1] <= moment]
    if not seen:
        return "CREATED", None
    if len(seen) == len(shipment["_timeline"]):
        outcome = shipment["_outcome"]
        return outcome, seen[-1][1] if outcome == "DELIVERED" else None
    return "IN_TRANSIT", None


def make_shipments(customers):
    span = int((SNAPSHOT - FIRST_SHIPMENT).total_seconds())
    created_times = sorted(
        FIRST_SHIPMENT + timedelta(seconds=random.randrange(span))
        for _ in range(N_SHIPMENTS))
    shipments = []
    for i, created in enumerate(created_times, start=1):
        customer = random.choice(customers)
        service = random.choices(["STANDARD", "NEXT_DAY"], [65, 35])[0]
        value = min(800.0, max(5.0, random.lognormvariate(3.7, 0.9)))
        outcome, timeline = build_timeline(customer["region"], service, created)
        shipment = {
            "shipment_id": i,
            "customer_id": customer["customer_id"],
            "region": customer["region"],
            "service_level": service,
            "parcel_value": Decimal(f"{value:.2f}"),
            "created_at": created,
            "promised_date": created.date() + timedelta(
                days=1 if service == "NEXT_DAY" else 3),
            "_outcome": outcome,
            "_timeline": timeline,
        }
        status, delivered_at = state_at(shipment, SNAPSHOT)
        shipment["status"] = status
        shipment["delivered_date"] = delivered_at.date() if delivered_at else None
        shipments.append(shipment)
    return shipments


def make_events(shipments):
    return [
        {"shipment_id": s["shipment_id"], "event_type": kind,
         "event_time": when, "depot": depot}
        for s in shipments
        for kind, when, depot in s["_timeline"] if when <= SNAPSHOT
    ]


def make_exceptions(shipments):
    exceptions = []
    for s in shipments:
        seen = [e for e in s["_timeline"] if e[1] <= SNAPSHOT]
        if not seen:
            continue
        failed = [t for kind, t, _ in seen if kind == "FAILED_ATTEMPT"]
        if failed:
            wanted = random.choices([0, 1, 2, 3], [15, 55, 22, 8])[0]
        else:
            wanted = random.choices([0, 1, 2], [93, 6, 1])[0]
        if not wanted:
            continue
        kinds = ["ADDRESS_ISSUE"]
        if failed:
            kinds.append("MISSED_DELIVERY")
        if s["status"] in ("DELIVERED", "RETURNED"):
            kinds.append("DAMAGED")
        if s["status"] == "FAILED":
            kinds.append("LOST")
        for kind in random.sample(kinds, min(wanted, len(kinds))):
            if kind in ("MISSED_DELIVERY", "LOST"):
                base = failed[-1]
            elif kind == "DAMAGED":
                base = seen[-1][1]
            else:
                base = seen[0][1]
            reported = base + timedelta(minutes=random.randint(20, 2880))
            if reported <= SNAPSHOT:
                exceptions.append({"shipment_id": s["shipment_id"],
                                   "exception_type": kind,
                                   "reported_at": reported})
    exceptions.sort(key=lambda e: e["reported_at"])
    for i, e in enumerate(exceptions, start=1):
        e["exception_id"] = i
    return exceptions


def make_payments(shipments, exceptions):
    chance = {"LOST": 0.8, "DAMAGED": 0.6, "MISSED_DELIVERY": 0.15,
              "ADDRESS_ISSUE": 0.03}
    payments = []
    for e in exceptions:
        if random.random() >= chance[e["exception_type"]]:
            continue
        paid = days_after(e["reported_at"], random.randint(2, 14), 9, 17)
        if paid > SNAPSHOT:
            continue
        value = shipments[e["shipment_id"] - 1]["parcel_value"]
        if e["exception_type"] == "LOST":
            amount = value
        elif e["exception_type"] == "DAMAGED":
            share = Decimal(random.randint(30, 100)) / 100
            amount = (value * share).quantize(Decimal("0.01"))
        else:
            amount = min(value, Decimal(random.choice(["5.00", "7.50", "10.00"])))
        payments.append({"shipment_id": e["shipment_id"],
                         "exception_id": e["exception_id"],
                         "amount": amount, "paid_at": paid,
                         "import_batch_id": f"PAY-{paid:%Y%m%d}"})
    return payments


def make_export(shipments):
    rows = []
    for run in EXPORT_RUNS:
        for s in shipments:
            if s["created_at"] > run:
                continue
            status, delivered_at = state_at(s, run)
            rows.append({
                "shipment_id": s["shipment_id"],
                "carrier_delivered_date":
                    delivered_at.date() if delivered_at else None,
                "carrier_status": status,
                "loaded_at": run,
            })
    for i, row in enumerate(rows, start=1):
        row["export_row_id"] = i
    return rows


def plant_defects(data):
    """Damage the clean data in place and return what was damaged."""
    customers = data["customers"]
    shipments = data["shipments"]
    export = data["carrier_export"]
    planted = {}

    export_rows = {}
    for row in export:
        export_rows.setdefault(row["shipment_id"], []).append(row)

    # Each shipment receives at most one shipment-level defect.
    used = set()

    def pick(count, condition=lambda s: True):
        pool = [s for s in shipments
                if s["shipment_id"] not in used and condition(s)]
        chosen = random.sample(pool, count)
        used.update(s["shipment_id"] for s in chosen)
        return chosen

    def delivered_before_export(s):
        status, _ = state_at(s, EXPORT_RUNS[-1])
        return status == "DELIVERED"

    # Duplicate customers
    by_customer = {}
    for s in shipments:
        by_customer.setdefault(s["customer_id"], []).append(s)
    originals = random.sample(
        [c for c in customers if len(by_customer.get(c["customer_id"], [])) >= 4],
        37)
    pairs, moved = [], []
    for n, original in enumerate(originals, start=1):
        copy = dict(original)
        copy["customer_id"] = N_CUSTOMERS + n
        copy["email"] = random.choice(
            [original["email"].upper(), original["email"].title()])
        copy["phone"] = random.choice(
            [original["phone"].replace(" ", ""),
             "+44 " + original["phone"][1:]])
        copy["postcode"] = random.choice(
            [original["postcode"].replace(" ", ""), original["postcode"].lower()])
        copy["full_name"] = random.choice(
            [original["full_name"], original["full_name"].upper(),
             original["full_name"].replace(" ", "  ")])
        copy["created_at"] = min(
            original["created_at"] + timedelta(days=random.randint(1, 90)),
            FIRST_SHIPMENT - timedelta(hours=random.randint(1, 72)))
        customers.append(copy)
        pairs.append((original["customer_id"], copy["customer_id"]))
        theirs = by_customer[original["customer_id"]]
        for s in random.sample(theirs, random.randint(1, 3)):
            s["customer_id"] = copy["customer_id"]
            moved.append(s["shipment_id"])
    used.update(moved)
    planted["duplicate_pairs"] = pairs
    planted["duplicate_moved"] = sorted(moved)

    # Orphan shipments
    chosen = pick(23)
    for s in chosen:
        s["customer_id"] = random.randint(9001, 9400)
    planted["orphan_shipments"] = sorted(s["shipment_id"] for s in chosen)

    # Orphan events
    orphans = []
    for missing_id in random.sample(range(20500, 29999), 19):
        start = FIRST_SHIPMENT + timedelta(
            seconds=random.randrange(170 * 86400))
        kinds = ["COLLECTED", "AT_DEPOT", "OUT_FOR_DELIVERY", "DELIVERED"]
        depot = random.choice(["Tamworth", "Wakefield", "Warrington"])
        for step, kind in enumerate(kinds[:3 if len(orphans) >= 54 else 4]):
            orphans.append({"shipment_id": missing_id, "event_type": kind,
                            "event_time": start + timedelta(hours=7 * step),
                            "depot": depot})
    orphans = orphans[:58]
    data["shipment_events"].extend(orphans)
    planted["orphan_events"] = len(orphans)
    planted["orphan_event_shipments"] = len({e["shipment_id"] for e in orphans})

    # Delivered before created (the carrier feed carries the same bad date)
    chosen = pick(31, delivered_before_export)
    for s in chosen:
        bad = s["created_at"].date() - timedelta(days=random.randint(1, 3))
        s["delivered_date"] = bad
        for row in export_rows[s["shipment_id"]]:
            if row["carrier_delivered_date"]:
                row["carrier_delivered_date"] = bad
    planted["before_created"] = sorted(s["shipment_id"] for s in chosen)

    # DELIVERED with no delivered_date
    chosen = pick(64, delivered_before_export)
    for s in chosen:
        s["delivered_date"] = None
    planted["null_delivered"] = sorted(s["shipment_id"] for s in chosen)

    # shipments and carrier_export disagree on the delivery date
    chosen = pick(143, delivered_before_export)
    for s in chosen:
        true_date = s["delivered_date"]
        options = [true_date + timedelta(days=d) for d in (-2, -1, 1, 2, 3)]
        options = [d for d in options
                   if s["created_at"].date() <= d <= EXPORT_RUNS[-1].date()]
        wrong = random.choice(options)
        for row in export_rows[s["shipment_id"]]:
            if row["carrier_delivered_date"]:
                row["carrier_delivered_date"] = wrong
    planted["date_conflict"] = sorted(s["shipment_id"] for s in chosen)

    # Missing promised_date
    chosen = pick(41)
    for s in chosen:
        s["promised_date"] = None
    planted["null_promised"] = sorted(s["shipment_id"] for s in chosen)

    # Missing email (never on a duplicate pair)
    in_pairs = {i for pair in pairs for i in pair}
    chosen = random.sample(
        [c for c in customers if c["customer_id"] not in in_pairs], 52)
    for c in chosen:
        c["email"] = None
    planted["null_email"] = sorted(c["customer_id"] for c in chosen)

    # Inconsistent region text
    for key, table, id_column, count in (
            ("region_shipments", shipments, "shipment_id", 287),
            ("region_customers", customers, "customer_id", 74)):
        pool = table
        if table is customers:
            pool = [c for c in customers if c["customer_id"] not in in_pairs]
        chosen = random.sample(pool, count)
        for row in chosen:
            row["region"] = random.choice(REGION_VARIANTS[row["region"]])
        planted[key] = [(row[id_column], row["region"]) for row in chosen]

    # Compensation payments repeated by an import retry
    payments = data["compensation_payments"]
    retried = random.sample(payments, 26)
    for p in retried:
        copy = dict(p)
        copy["import_batch_id"] = p["import_batch_id"] + "-R1"
        payments.append(copy)
    planted["retried_exceptions"] = sorted(p["exception_id"] for p in retried)
    planted["retried_amount"] = sum(p["amount"] for p in retried)

    # The stale export needs no damage: EXPORT_RUNS simply stops early.
    return planted


def number_rows(rows, id_column, time_column):
    """Assign ids in time order so appended rows do not stand out."""
    rows.sort(key=lambda r: r[time_column])
    for i, row in enumerate(rows, start=1):
        row[id_column] = i


def build():
    random.seed(SEED)
    customers = make_customers()
    shipments = make_shipments(customers)
    exceptions = make_exceptions(shipments)
    data = {
        "customers": customers,
        "shipments": shipments,
        "shipment_events": make_events(shipments),
        "delivery_exceptions": exceptions,
        "compensation_payments": make_payments(shipments, exceptions),
        "carrier_export": make_export(shipments),
    }
    planted = plant_defects(data)
    number_rows(data["shipment_events"], "event_id", "event_time")
    number_rows(data["compensation_payments"], "payment_id", "paid_at")
    return data, planted


def read_env():
    if not ENV_FILE.exists():
        sys.exit(f"Missing {ENV_FILE}")
    settings = {}
    for line in ENV_FILE.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        settings[key.strip()] = value
    missing = [k for k in ("MYSQL_HOST", "MYSQL_USER", "MYSQL_PASSWORD")
               if k not in settings]
    if missing:
        sys.exit(f".env is missing: {', '.join(missing)}")
    return settings


def load(data, reset):
    import pymysql

    env = read_env()
    connection = pymysql.connect(
        host=env["MYSQL_HOST"], port=int(env.get("MYSQL_PORT", 3306)),
        user=env["MYSQL_USER"], password=env["MYSQL_PASSWORD"],
        database=DATABASE, charset="utf8mb4", autocommit=False,
        # TLS lets MySQL 8 password login work without the 'cryptography'
        # package. The server certificate is not verified (local lab use).
        ssl={"check_hostname": False})
    try:
        with connection.cursor() as cursor:
            occupied = []
            for table in COLUMNS:
                cursor.execute(f"SELECT EXISTS(SELECT 1 FROM {table})")
                if cursor.fetchone()[0]:
                    occupied.append(table)
            if occupied:
                if not reset:
                    sys.exit(f"Tables already hold data ({', '.join(occupied)}). "
                             "Nothing changed. Use --reset to replace it.")
                answer = input("Delete ALL rows in the six riverbend tables? "
                               "Type yes to continue: ")
                if answer.strip().lower() != "yes":
                    sys.exit("Cancelled. Nothing changed.")
                for table in reversed(list(COLUMNS)):  # children first
                    cursor.execute(f"DELETE FROM {table}")
            for table, columns in COLUMNS.items():
                sql = (f"INSERT INTO {table} ({', '.join(columns)}) VALUES "
                       f"({', '.join(['%s'] * len(columns))})")
                cursor.executemany(
                    sql, [tuple(row[c] for c in columns) for row in data[table]])
                print(f"{table}: {len(data[table]):,} rows")
        connection.commit()
        print("Load committed.")
    finally:
        connection.close()  # an uncommitted transaction is rolled back


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--reset", action="store_true",
                        help="delete existing rows before loading")
    args = parser.parse_args()
    data, _ = build()
    load(data, args.reset)


if __name__ == "__main__":
    main()
