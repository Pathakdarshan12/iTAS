"""
Run the SQL scripts and the ETL procedure in a throwaway Snowflake schema.

    python snowflake/check_pipeline.py --role SYSADMIN
    python snowflake/check_pipeline.py --role SYSADMIN --empty   # don't copy existing data

Creates <database>.ITAS_CHECK_<random> as a clone of the configured schema, tests there,
then drops it. The configured schema is only read (by CLONE). The role needs CREATE SCHEMA
on the database and, for the clone, privileges on the source schema's objects. The ingestion
role is deliberately too limited, so pass another one with --role. Uses warehouse credits.
"""
import argparse
import csv
import json
import os
import re
import sys
import tempfile
import uuid
from io import StringIO

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

from snowflake.connector.util_text import split_statements  # noqa: E402
from snowflake_connection import SnowflakeConnection  # noqa: E402

PREFIX = 'ITAS_CHECK_'
IDENTIFIER = re.compile(r'[A-Za-z_][A-Za-z0-9_$]*')
EXTRACTED = ('JOB_EXTRACTED_SKILLS', 'JOB_EXTRACTED_REQUIREMENTS', 'JOB_EXTRACTED_BENEFITS')
COLUMNS = (
    'id site job_url job_url_direct title company location date_posted job_type salary_source interval '
    'min_amount max_amount currency is_remote job_level job_function listing_type emails description '
    'company_industry company_url company_logo company_url_direct company_addresses company_num_employees '
    'company_revenue company_description skills experience_range company_rating company_reviews_count '
    'vacancy_count work_from_home_type'
).split()


class Checker:
    def __init__(self, sf, schema):
        self.sf = sf
        self.schema = schema
        self.tag = uuid.uuid4().hex[:8]
        self.passed = 0
        self.failed = []

    # --- helpers -----------------------------------------------------------
    def query(self, sql, params=None):
        return self.sf.execute_query(sql, params)

    def value(self, sql, params=None):
        return self.query(sql, params)[0][0]

    def check(self, label, got, want):
        if got == want:
            self.passed += 1
            print(f'  ok    {label}')
        else:
            self.failed.append(label)
            print(f'  FAIL  {label}\n          got:  {got!r}\n          want: {want!r}')

    def require_test_schema(self):
        current = self.value('SELECT CURRENT_SCHEMA()')
        if current != self.schema:
            raise RuntimeError(f'Refusing to continue: current schema is {current}, expected {self.schema}')

    def run_file(self, name):
        with open(os.path.join(ROOT, 'snowflake', name), encoding='utf-8') as f:
            sql = f.read()
        for statement, _ in split_statements(StringIO(sql)):
            bare = re.sub(r'^\s*--.*$', '', statement, flags=re.M).strip()
            if not bare:
                continue
            # The scripts must use unqualified names, or they would leave the test schema
            if re.search(r'\bUSE\s+(?:ROLE|DATABASE|SCHEMA)\b|\b\w+\.DEV\.', bare, re.I):
                raise RuntimeError(f'{name} refers to another schema; refusing to run it')
            try:
                self.query(statement)
            except Exception as e:
                raise RuntimeError(f'{name} failed at: {bare[:80]!r}\n{e}') from e

    def url(self, name):
        return f'https://{self.tag}.invalid/{name}'

    def load(self, name, rows):
        """Upload rows as scrape_jobs.py does, call the procedure and return its message."""
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, f'{self.tag}_{name}.csv')
            with open(path, 'w', encoding='utf-8', newline='') as f:
                # Same options pandas.to_csv gets in scrape_jobs.py
                writer = csv.writer(f, delimiter='|', quoting=csv.QUOTE_NONNUMERIC, escapechar='\\')
                writer.writerow(COLUMNS)
                for row in rows:
                    writer.writerow([row.get(c, '') for c in COLUMNS])
            uri = path.replace('\\', '/')
            self.query(f"PUT 'file://{uri}' @scrapped_jobs AUTO_COMPRESS=FALSE OVERWRITE=TRUE")
        return self.value(f"CALL sp_etl_jobs_pipeline('@scrapped_jobs/{self.tag}_{name}.csv')")

    def job(self, name):
        rows = self.query('SELECT TITLE, DESCRIPTION, COMPANY_RATING::STRING FROM JOBS WHERE JOB_URL = %s',
                          (self.url(name),))
        return [tuple(r) for r in rows]

    def counts(self, tables):
        return {t: self.value(f'SELECT COUNT(*) FROM {t}') for t in tables}

    # --- tests -------------------------------------------------------------
    def test_scripts_rerun(self):
        print('\nScripts run, and rerun without losing data')
        tables = ('JOBS', 'JOBS_LOAD', 'JOBS_STAGE', 'BATCH_LOG')
        self.run_file('job_etl_pipeline.sql')
        before = self.counts(tables)
        self.run_file('job_etl_pipeline.sql')
        self.check('job_etl_pipeline.sql rerun keeps every row', self.counts(tables), before)
        self.run_file('job_extract.sql')
        first = self.counts(EXTRACTED)
        self.run_file('job_extract.sql')
        self.check('job_extract.sql rerun adds no duplicates', self.counts(EXTRACTED), first)
        dupes = self.value('SELECT COUNT(*) - COUNT(DISTINCT SKILL_NAME) FROM SKILLS_MASTER')
        self.check('SKILLS_MASTER has no duplicate skills', int(dupes), 0)

    def test_salary(self):
        print('\nSalary decimals')
        self.load('salary', [dict(id='5', job_url=self.url('s'), title='Hourly', min_amount=25.5, max_amount=30.75)])
        rows = self.query('SELECT MIN_AMOUNT::STRING, MAX_AMOUNT::STRING FROM JOBS WHERE JOB_URL = %s',
                          (self.url('s'),))
        self.check('decimals kept', [tuple(r) for r in rows], [('25.50', '30.75')])

    def test_load(self):
        print('\nLoading')
        text = 'Say "hi" | pipe\nC:\\temp\nend'
        one = dict(id='1', job_url=self.url('a'), title='Data Engineer', description=text, company_rating=4.3)
        message = self.load('insert', [one, dict(one, id='2'), dict(id='3', job_url=self.url('b'), title='QA')])
        self.check('load reports success', message.split(' ')[0], 'SUCCESS')
        self.check('insert: duplicate merged, spaces, rating and special characters kept',
                   self.job('a'), [('Data Engineer', text, '4.30')])
        self.check('counts in message', re.findall(r'(?:File: |Loaded: |Staged: |Inserted: |Updated: )(\d+)',
                                                   message.split('Rows in')[1]), ['3', '3', '2', '2', '0'])

        message = self.load('update', [dict(one, title='Senior Data Engineer', description='', company_rating=4.5),
                                       dict(id='3', job_url=self.url('b'), title='QA')])
        self.check('update: changed values saved, blank description ignored',
                   self.job('a'), [('Senior Data Engineer', text, '4.50')])
        self.check('only the changed job counts as updated',
                   re.findall(r'(?:Inserted|Updated): (\d+)', message), ['0', '1'])

    def test_rollback(self):
        print('\nFailure and retry')
        row = [dict(id='9', job_url=self.url('c'), title='New')]
        # Hiding JOBS makes the procedure fail after it has loaded and staged the rows
        self.query('ALTER TABLE JOBS RENAME TO JOBS_HIDDEN')
        try:
            message = self.load('retry', row)
        finally:
            self.query('ALTER TABLE JOBS_HIDDEN RENAME TO JOBS')
        self.check('failure is reported', message.split(' ')[0], 'FAILED')
        left = [self.value(f'SELECT COUNT(*) FROM {t} WHERE JOB_URL = %s', (self.url('c'),))
                for t in ('JOBS_LOAD', 'JOBS_STAGE')]
        self.check('failed load leaves no rows behind', left, [0, 0])
        status = self.value('SELECT STATUS FROM BATCH_LOG WHERE FILE_NAME = %s', (f'{self.tag}_retry.csv',))
        self.check('failure is logged', status, 'FAILED')
        self.check('retry succeeds', self.load('retry', row).split(' ')[0], 'SUCCESS')
        self.check('retry loads the job', [r[0] for r in self.job('c')], ['New'])

    def test_extraction(self):
        print('\nExtraction')
        text = 'Skills: C++, VB.NET, PySpark\nWe go to market.\nExp: 3\\-5 years. Bachelor required.'
        self.load('extract', [dict(id='7', job_url=self.url('d'), title='Dev', description=text)])
        job_id = self.value('SELECT JOB_ID FROM JOBS WHERE JOB_URL = %s', (self.url('d'),))
        message = self.value('CALL sp_python_extract_single_job(%s)', (int(job_id),))
        self.check('single-job procedure succeeds', message.split(' ')[0], 'Successfully')
        rows = self.query('SELECT SKILL_NAME FROM JOB_EXTRACTED_SKILLS WHERE JOB_ID = %s', (int(job_id),))
        self.check('skills', sorted(r[0] for r in rows), ['.NET', 'Apache Spark', 'C++'])
        rows = self.query('SELECT REQUIREMENT_VALUE FROM JOB_EXTRACTED_REQUIREMENTS '
                          "WHERE JOB_ID = %s AND REQUIREMENT_TYPE = 'Experience Years'", (int(job_id),))
        self.check('experience', [r[0] for r in rows], ['3-5 years'])

    def run(self):
        tests = (self.test_scripts_rerun, self.test_salary, self.test_load, self.test_rollback, self.test_extraction)
        for test in tests:
            self.require_test_schema()
            try:
                test()
            except Exception as e:
                self.failed.append(test.__name__)
                print(f'  ERROR {test.__name__}: {e}')
                if test == self.test_scripts_rerun:
                    print('  The scripts did not run, so the remaining tests are skipped.')
                    break
                # Leave no open transaction behind for the next test
                self.query('ROLLBACK')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--role', help='role to use (default: SNOWFLAKE_ROLE)')
    parser.add_argument('--warehouse', help='warehouse to use (default: SNOWFLAKE_WAREHOUSE)')
    parser.add_argument('--empty', action='store_true', help='start from an empty schema instead of a clone')
    parser.add_argument('--keep', action='store_true', help="don't drop the test schema afterwards")
    args = parser.parse_args(argv)

    sf = SnowflakeConnection(role=args.role, warehouse=args.warehouse)
    for name, value in (('SNOWFLAKE_DATABASE', sf.database), ('SNOWFLAKE_SCHEMA', sf.schema)):
        if not value or not IDENTIFIER.fullmatch(value):
            sys.exit(f'{name} must be set to a plain identifier')

    schema = f'{PREFIX}{uuid.uuid4().hex[:12].upper()}'
    target = f'{sf.database}.{schema}'
    source = f'{sf.database}.{sf.schema}'
    checker = Checker(sf, schema)
    created = False
    try:
        sf.connect()
        checker.query(f'CREATE SCHEMA {target}' + ('' if args.empty else f' CLONE {source}'))
        created = True
        print(f'Created {target}' + ('' if args.empty else f' as a clone of {source}'))
        checker.query(f'USE SCHEMA {target}')
        checker.run()
    finally:
        try:
            if created and args.keep:
                print(f'\nKept {target}. Remove it with: DROP SCHEMA {target};')
            elif created:
                try:
                    checker.query(f'DROP SCHEMA IF EXISTS {target}')
                    print(f'\nDropped {target}')
                except Exception as e:
                    print(f'\nCould not drop the test schema ({e}).\nRemove it with: DROP SCHEMA {target};')
        finally:
            sf.close()

    print(json.dumps({'passed': checker.passed, 'failed': checker.failed}, indent=2))
    return 1 if checker.failed or not checker.passed else 0


if __name__ == '__main__':
    sys.exit(main())
