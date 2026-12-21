USE riverbend;

-- Region mapping: messy value (trimmed, lower case) -> standard region
-- Decision recorded: Greater London -> London, East Anglia -> East of England,
-- The Midlands -> Midlands. Riverbend to confirm.
CREATE TABLE region_map (
  region_raw VARCHAR(50) PRIMARY KEY,
  region_std VARCHAR(50) NOT NULL
);

INSERT INTO region_map (region_raw, region_std) VALUES
('london','London'), ('greater london','London'),
('east of england','East of England'), ('east anglia','East of England'),
('midlands','Midlands'), ('the midlands','Midlands'),
('north east','North East'), ('n east','North East'), ('north-east','North East'), ('northeast','North East'),
('north west','North West'), ('n west','North West'), ('north-west','North West'), ('northwest','North West'),
('south east','South East'), ('s east','South East'), ('south-east','South East'), ('southeast','South East'),
('south west','South West'), ('s west','South West'), ('south-west','South West'), ('southwest','South West'),
('northern ireland','Northern Ireland'), ('n ireland','Northern Ireland'), ('ni','Northern Ireland'),
('scotland','Scotland'), ('wales','Wales'),
('yorkshire','Yorkshire'), ('yorks','Yorkshire');

-- CHECK: every shipment region must map. Should return 0 rows.
-- HINT: the two functions that remove spaces and case
SELECT DISTINCT s.region
FROM shipments s
LEFT JOIN region_map m ON m.region_raw = lower(trim(s.region))
WHERE m.region_raw IS NULL;