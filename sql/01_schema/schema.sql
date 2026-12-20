-- Riverbend Logistics (fictional UK parcel carrier) - MySQL 8 schema.
-- Creates only; never drops. Running it twice fails on the first CREATE TABLE
-- and leaves existing data untouched.
-- This mimics a legacy system: not every relationship or rule is enforced.

-- GRAIN (what one row represents)
-- customers:             one row per customer (intended; verify no duplicate people in Task 3)
-- shipments:             one row per shipment
-- shipment_events:       one row per tracking event (scan) of a shipment; many per shipment
-- delivery_exceptions:   one row per exception reported on a shipment; 0 or more per shipment
-- compensation_payments: one row per payment, linked to an exception and a shipment
-- carrier_export:        one row per shipment per nightly export run (shipment_id + loaded_at)

CREATE DATABASE IF NOT EXISTS riverbend
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;

USE riverbend;

CREATE TABLE customers (
  customer_id INT UNSIGNED NOT NULL,
  full_name   VARCHAR(100) NOT NULL,
  email       VARCHAR(150) NULL,
  phone       VARCHAR(20)  NOT NULL,
  postcode    VARCHAR(10)  NOT NULL,
  region      VARCHAR(30)  NOT NULL,
  created_at  DATETIME     NOT NULL,
  PRIMARY KEY (customer_id)
);

CREATE TABLE shipments (
  shipment_id    INT UNSIGNED  NOT NULL,
  customer_id    INT UNSIGNED  NOT NULL,
  region         VARCHAR(30)   NOT NULL,
  service_level  VARCHAR(10)   NOT NULL,
  parcel_value   DECIMAL(10,2) NOT NULL,
  created_at     DATETIME      NOT NULL,
  promised_date  DATE          NULL,
  delivered_date DATE          NULL,
  status         VARCHAR(12)   NOT NULL,
  PRIMARY KEY (shipment_id),
  KEY ix_shipments_customer (customer_id),
  KEY ix_shipments_created (created_at),
  CONSTRAINT ck_shipments_service CHECK (service_level IN ('STANDARD', 'NEXT_DAY')),
  CONSTRAINT ck_shipments_value CHECK (parcel_value >= 0),
  CONSTRAINT ck_shipments_status
    CHECK (status IN ('CREATED', 'IN_TRANSIT', 'DELIVERED', 'FAILED', 'RETURNED'))
);

CREATE TABLE shipment_events (
  event_id    INT UNSIGNED NOT NULL,
  shipment_id INT UNSIGNED NOT NULL,
  event_type  VARCHAR(20)  NOT NULL,
  event_time  DATETIME     NOT NULL,
  depot       VARCHAR(40)  NOT NULL,
  PRIMARY KEY (event_id),
  KEY ix_events_shipment (shipment_id, event_time),
  CONSTRAINT ck_events_type CHECK (event_type IN
    ('COLLECTED', 'AT_DEPOT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED_ATTEMPT'))
);

CREATE TABLE delivery_exceptions (
  exception_id   INT UNSIGNED NOT NULL,
  shipment_id    INT UNSIGNED NOT NULL,
  exception_type VARCHAR(20)  NOT NULL,
  reported_at    DATETIME     NOT NULL,
  PRIMARY KEY (exception_id),
  KEY ix_exceptions_shipment (shipment_id),
  CONSTRAINT fk_exceptions_shipment
    FOREIGN KEY (shipment_id) REFERENCES shipments (shipment_id),
  CONSTRAINT ck_exceptions_type CHECK (exception_type IN
    ('DAMAGED', 'MISSED_DELIVERY', 'ADDRESS_ISSUE', 'LOST'))
);

CREATE TABLE compensation_payments (
  payment_id      INT UNSIGNED  NOT NULL,
  shipment_id     INT UNSIGNED  NOT NULL,
  exception_id    INT UNSIGNED  NOT NULL,
  amount          DECIMAL(10,2) NOT NULL,
  paid_at         DATETIME      NOT NULL,
  import_batch_id VARCHAR(30)   NOT NULL,
  PRIMARY KEY (payment_id),
  KEY ix_payments_shipment (shipment_id),
  KEY ix_payments_exception (exception_id),
  CONSTRAINT fk_payments_shipment
    FOREIGN KEY (shipment_id) REFERENCES shipments (shipment_id),
  CONSTRAINT ck_payments_amount CHECK (amount > 0)
);

-- One row per shipment per nightly export run; loaded_at identifies the run.
CREATE TABLE carrier_export (
  export_row_id          INT UNSIGNED NOT NULL,
  shipment_id            INT UNSIGNED NOT NULL,
  carrier_delivered_date DATE         NULL,
  carrier_status         VARCHAR(12)  NOT NULL,
  loaded_at              DATETIME     NOT NULL,
  PRIMARY KEY (export_row_id),
  UNIQUE KEY ux_export_shipment_run (shipment_id, loaded_at),
  KEY ix_export_loaded (loaded_at)
);
