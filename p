

-- Drop in safe order for idempotency
DROP TABLE IF EXISTS assignments;
DROP TABLE IF EXISTS projects;
DROP TABLE IF EXISTS employees;
DROP TABLE IF EXISTS departments;

-- Oracle compatibility (uncomment when needed)
-- BEGIN
--   EXECUTE IMMEDIATE 'DROP TABLE assignments';
-- EXCEPTION WHEN OTHERS THEN NULL; END;
-- /

CREATE TABLE departments (
  dept_id      INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  dept_name    VARCHAR(100) NOT NULL UNIQUE,
  cost_center  VARCHAR(20)  NOT NULL
);

CREATE TABLE employees (
  emp_id       INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  full_name    VARCHAR(120) NOT NULL,
  email        VARCHAR(180) NOT NULL UNIQUE,
  hire_date    DATE         NOT NULL,
  base_salary  DECIMAL(12,2) NOT NULL CHECK (base_salary >= 0),
  dept_id      INTEGER NOT NULL REFERENCES departments(dept_id),
  status       VARCHAR(12) NOT NULL CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE projects (
  proj_id      INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  proj_code    VARCHAR(30) NOT NULL UNIQUE,
  proj_name    VARCHAR(150) NOT NULL,
  start_date   DATE NOT NULL,
  end_date     DATE,
  billable     BOOLEAN NOT NULL DEFAULT TRUE,
  owner_dept   INTEGER NOT NULL REFERENCES departments(dept_id)
);

CREATE TABLE assignments (
  emp_id     INTEGER NOT NULL REFERENCES employees(emp_id),
  proj_id    INTEGER NOT NULL REFERENCES projects(proj_id),
  role       VARCHAR(60) NOT NULL,
  weekly_hrs INTEGER NOT NULL CHECK (weekly_hrs BETWEEN 1 AND 60),
  assigned_on DATE NOT NULL DEFAULT CURRENT_DATE,
  PRIMARY KEY(emp_id, proj_id)
);

-- Helpful indexes
CREATE INDEX idx_emp_dept ON employees(dept_id);
CREATE INDEX idx_asg_proj ON assignments(proj_id);


/* ---------- 2) SEED DATA ---------- */
INSERT INTO departments (dept_name, cost_center) VALUES
  ('Consulting', 'CC100'),
  ('Engineering', 'CC200'),
  ('Cloud & Infra', 'CC300');

INSERT INTO employees (full_name, email, hire_date, base_salary, dept_id, status) VALUES
  ('Riya Shah', 'riya.shah@example.com', DATE '2022-04-01', 850000.00, 2, 'ACTIVE'),
  ('Arjun Mehta', 'arjun.mehta@example.com', DATE '2021-09-15', 950000.00, 2, 'ACTIVE'),
  ('Neha Iyer', 'neha.iyer@example.com', DATE '2023-01-10', 700000.00, 1, 'ACTIVE'),
  ('Vikram Rao', 'vikram.rao@example.com', DATE '2020-07-20', 1200000.00, 3, 'INACTIVE');

INSERT INTO projects (proj_code, proj_name, start_date, end_date, billable, owner_dept) VALUES
  ('GNC-CRM', 'GenC CRM Modernization', DATE '2024-02-01', NULL, TRUE, 1),
  ('DAT-PIP', 'Data Lake Ingestion Pipeline', DATE '2023-11-01', NULL, TRUE, 2),
  ('OPS-AUT', 'Ops Automation Toolkit', DATE '2023-06-01', DATE '2024-06-30', FALSE, 3);

INSERT INTO assignments (emp_id, proj_id, role, weekly_hrs, assigned_on) VALUES
  (1, 1, 'Backend Developer', 32, DATE '2024-02-05'),
  (2, 1, 'Tech Lead',         40, DATE '2024-02-01'),
  (3, 2, 'Data Analyst',      28, DATE '2024-01-15');


/* ---------- 3) QUERIES THAT SHOW SKILL ---------- */

-- A) Active projects with headcount & average salary (JOIN + GROUP BY)
SELECT
  p.proj_code,
  p.proj_name,
  COUNT(a.emp_id)               AS headcount,
  ROUND(AVG(e.base_salary), 2)  AS avg_salary
FROM projects p
LEFT JOIN assignments a ON a.proj_id = p.proj_id
LEFT JOIN employees  e ON e.emp_id = a.emp_id AND e.status = 'ACTIVE'
WHERE p.end_date IS NULL
GROUP BY p.proj_code, p.proj_name
ORDER BY headcount DESC;

-- B) Top-3 paid employees per department (WINDOW FUNCTION)
WITH ranked AS (
  SELECT
    e.emp_id, e.full_name, e.base_salary, d.dept_name,
    ROW_NUMBER() OVER (
      PARTITION BY d.dept_id ORDER BY e.base_salary DESC
    ) AS rn
  FROM employees e
  JOIN departments d ON d.dept_id = e.dept_id
  WHERE e.status = 'ACTIVE'
)
SELECT dept_name, full_name, base_salary
FROM ranked
WHERE rn <= 3
ORDER BY dept_name, base_salary DESC;

-- C) Capacity check: people over 40 hrs/week across projects (CTE + HAVING)
WITH weekly_load AS (
  SELECT a.emp_id, SUM(a.weekly_hrs) AS total_hrs
  FROM assignments a
  GROUP BY a.emp_id
)
SELECT e.full_name, wl.total_hrs
FROM weekly_load wl
JOIN employees e ON e.emp_id = wl.emp_id
WHERE wl.total_hrs > 40;

-- D) Billable utilization of each department (CASE + aggregation)
SELECT
  d.dept_name,
  SUM(CASE WHEN p.billable THEN a.weekly_hrs ELSE 0 END) AS billable_hrs,
  SUM(a.weekly_hrs) AS total_hrs,
  ROUND(100.0 * SUM(CASE WHEN p.billable THEN a.weekly_hrs ELSE 0 END) / NULLIF(SUM(a.weekly_hrs),0), 2) AS utilization_pct
FROM departments d
LEFT JOIN projects p ON p.owner_dept = d.dept_id
LEFT JOIN assignments a ON a.proj_id = p.proj_id
GROUP BY d.dept_name
ORDER BY utilization_pct DESC NULLS LAST;


/* ---------- 4) VIEW ---------- */
CREATE OR REPLACE VIEW vw_active_assignments AS
SELECT e.full_name, e.email, d.dept_name, p.proj_code, p.proj_name, a.role, a.weekly_hrs
FROM assignments a
JOIN employees e  ON e.emp_id = a.emp_id AND e.status = 'ACTIVE'
JOIN projects  p  ON p.proj_id = a.proj_id AND p.end_date IS NULL
JOIN departments d ON d.dept_id = e.dept_id;


/* ---------- 5) PROCEDURE (T-SQL & PL/SQL) ---------- */

-- SQL Server / Azure SQL version (T-SQL)
-- GO
-- CREATE OR ALTER PROCEDURE dbo.AssignEmployeeToProject
--   @emp_id INT, @proj_id INT, @role NVARCHAR(60), @weekly_hrs INT
-- AS
-- BEGIN
--   SET NOCOUNT ON;
--   IF @weekly_hrs NOT BETWEEN 1 AND 60
--     THROW 50001, 'weekly_hrs must be 1..60', 1;
--   IF NOT EXISTS (SELECT 1 FROM employees WHERE emp_id=@emp_id AND status='ACTIVE')
--     THROW 50002, 'Employee not ACTIVE', 1;
--   IF NOT EXISTS (SELECT 1 FROM projects WHERE proj_id=@proj_id AND end_date IS NULL)
--     THROW 50003, 'Project not active', 1;
--   MERGE assignments AS tgt
--   USING (SELECT @emp_id emp_id, @proj_id proj_id) src
--   ON (tgt.emp_id=src.emp_id AND tgt.proj_id=src.proj_id)
--   WHEN MATCHED THEN
--     UPDATE SET role=@role, weekly_hrs=@weekly_hrs
--   WHEN NOT MATCHED THEN
--     INSERT(emp_id, proj_id, role, weekly_hrs, assigned_on)
--     VALUES(@emp_id, @proj_id, @role, @weekly_hrs, GETDATE());
-- END;
-- GO

-- Oracle version (PL/SQL)
-- CREATE OR REPLACE PROCEDURE assign_employee_to_project(
--   p_emp_id IN NUMBER, p_proj_id IN NUMBER, p_role IN VARCHAR2, p_weekly_hrs IN NUMBER
-- ) AS
--   v_exists NUMBER;
-- BEGIN
--   IF p_weekly_hrs < 1 OR p_weekly_hrs > 60 THEN
--     RAISE_APPLICATION_ERROR(-20001, 'weekly_hrs must be 1..60');
--   END IF;
--   SELECT COUNT(*) INTO v_exists FROM employees WHERE emp_id=p_emp_id AND status='ACTIVE';
--   IF v_exists=0 THEN RAISE_APPLICATION_ERROR(-20002, 'Employee not ACTIVE'); END IF;
--   SELECT COUNT(*) INTO v_exists FROM projects WHERE proj_id=p_proj_id AND end_date IS NULL;
--   IF v_exists=0 THEN RAISE_APPLICATION_ERROR(-20003, 'Project not active'); END IF;
--   MERGE INTO assignments tgt
--   USING (SELECT p_emp_id emp_id, p_proj_id proj_id FROM dual) src
--   ON (tgt.emp_id=src.emp_id AND tgt.proj_id=src.proj_id)
--   WHEN MATCHED THEN
--     UPDATE SET role=p_role, weekly_hrs=p_weekly_hrs, assigned_on=SYSDATE
--   WHEN NOT MATCHED THEN
--     INSERT (emp_id, proj_id, role, weekly_hrs, assigned_on)
--     VALUES (p_emp_id, p_proj_id, p_role, p_weekly_hrs, SYSDATE);
-- END;
-- /


/* ---------- 6) CLEAN SELECTS YOU CAN SCREENSHOT ---------- */
SELECT * FROM vw_active_assignments;
SELECT proj_code, proj_name, headcount
FROM (
  SELECT p.proj_code, p.proj_name, COUNT(a.emp_id) AS headcount
  FROM projects p LEFT JOIN assignments a ON a.proj_id=p.proj_id
  WHERE p.end_date IS NULL
  GROUP BY p.proj_code, p.proj_name
) s
ORDER BY headcount DESC;
"""
with open('/mnt/data/cognizant_sql_showcase.sql', 'w', encoding='utf-8') as f:
    f.write(sql_content)
'/mnt/data/cognizant_sql_showcase.sql'
