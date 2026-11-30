import csv
import os
import uuid
import hashlib
import time
import pandas as pd
from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from dotenv import load_dotenv
from jobspy import scrape_jobs
from home.models import Jobs
from datetime import datetime
from snowflake_connection import SnowflakeConnection
import traceback

load_dotenv()
sf = SnowflakeConnection()


# Google is left out: JobSpy says Google Jobs is currently unavailable
BOARDS = ['indeed', 'linkedin', 'naukri', 'glassdoor']

# Snowflake's COPY reads the CSV by position, so the order must not follow the library's
COLUMNS = (
    'id site job_url job_url_direct title company location date_posted job_type salary_source interval '
    'min_amount max_amount currency is_remote job_level job_function listing_type emails description '
    'company_industry company_url company_logo company_url_direct company_addresses company_num_employees '
    'company_revenue company_description skills experience_range company_rating company_reviews_count '
    'vacancy_count work_from_home_type'
).split()

RATE_LIMIT_WAIT = 90  # seconds


class Command(BaseCommand):
    help = 'Scrapes job data and saves it to the database'

    def add_arguments(self, parser):
        parser.add_argument('--search', action='append', help='Search term; repeat for several')
        parser.add_argument('--location', default='Pune, Maharashtra, India')
        parser.add_argument('--hours', type=int, default=168, help='Maximum age of a posting (default: 7 days)')
        parser.add_argument('--results', type=int, default=100, help='Maximum results per board and search term')
        parser.add_argument('--boards', nargs='+', choices=BOARDS, default=BOARDS)

    def scrape_board(self, board, search_term, options):
        """Return (jobs, error) for one board, waiting out a rate limit once."""
        for attempt in (1, 2):
            try:
                jobs = scrape_jobs(
                    site_name=[board],
                    search_term=search_term,
                    location=options['location'],
                    results_wanted=options['results'],
                    hours_old=options['hours'],
                    country_indeed='India',
                    fetch_description=True,
                )
                error = (jobs.attrs.get('errors') or {}).get(board)
            except Exception as e:
                jobs, error = pd.DataFrame(), str(e)
            if attempt == 2 or not error or '429' not in error or len(jobs):
                return jobs, error
            self.stdout.write(f'{board}: rate limited, retrying in {RATE_LIMIT_WAIT}s')
            time.sleep(RATE_LIMIT_WAIT)

    def scrape_all(self, options):
        found, failed = [], []
        for search_term in options['search'] or ['data engineer']:
            for board in options['boards']:
                jobs, error = self.scrape_board(board, search_term, options)
                self.stdout.write(f'{board}: {len(jobs)} jobs for "{search_term}"')
                if error:
                    failed.append(board)
                    self.stderr.write(self.style.WARNING(f'{board} reported: {error[:200]}'))
                if len(jobs):
                    found.append(jobs)
        if not found:
            raise CommandError('No jobs found' + (f"; boards with errors: {', '.join(failed)}" if failed else ''))
        # astype(object) keeps a column that is empty on one board from changing another's values
        jobs_df = pd.concat([f.reindex(columns=COLUMNS).astype(object) for f in found], ignore_index=True)
        return jobs_df.drop_duplicates('job_url').reset_index(drop=True)

    def handle(self, *args, **options):
        # Generate batch ID for this scraping session
        batch_id = str(uuid.uuid4())
        scraped_at = datetime.now().isoformat()

        # Create the output folder first so a path problem can't discard a finished scrape
        output_dir = os.path.join(settings.BASE_DIR, 'scrapped_jobs')
        os.makedirs(output_dir, exist_ok=True)

        jobs_df = self.scrape_all(options)
        try:
            timestamp = datetime.now().strftime("%d-%m-%Y-%H-%M-%S")
            filename = f"jobs_{timestamp}.csv"
            filepath = os.path.join(output_dir, filename)

            # Save to CSV for backup
            jobs_df.to_csv(
                filepath,
                sep="|",
                quoting=csv.QUOTE_NONNUMERIC,
                escapechar="\\",
                index=False
            )
            self.stdout.write(self.style.SUCCESS(f'Saved {len(jobs_df)} jobs to {filename}'))

        except Exception as e:
            self.stderr.write(self.style.ERROR(f'Error saving the CSV: {e}'))
            return

        # Save to database
        created_count = 0
        refreshed_count = 0
        error_count = 0

        # Column sizes come from the model so the two can't drift apart
        max_lengths = {f.name: f.max_length for f in Jobs._meta.concrete_fields}

        def field_str(row, name):
            """Return the row's value as text that fits the model column."""
            value = row.get(name)
            if value is None or (pd.api.types.is_scalar(value) and pd.isna(value)):  # None, NaN, NaT, NA
                return ''
            text = str(value)
            if len(text) <= max_lengths[name]:
                return text
            if name == 'job_url':
                raise ValueError(f'job_url exceeds {max_lengths[name]} characters')
            # A shortened URL is a broken link, so drop it instead
            return '' if '_url' in name or name == 'company_logo' else text[:max_lengths[name]]

        # Generate unique IDs
        def generate_job_id(row, index):
            """Generate a unique ID for the job"""
            # Try to use existing ID from scraper
            raw_id = row.get('id')
            if raw_id is not None and not (isinstance(raw_id, float) and raw_id != raw_id):  # Not None and not NaN
                str_id = str(raw_id).strip()
                if str_id:  # Not empty after stripping
                    return str_id[:255]  # Ensure it fits in the field

            # Create ID from job_url if available
            job_url = row.get('job_url')
            if job_url is not None and str(job_url).strip():
                # Use hash of URL for consistent ID
                url_hash = hashlib.md5(str(job_url).encode()).hexdigest()[:16]
                return f"job-{url_hash}"

            # Fallback: create ID from batch_id, index and timestamp
            timestamp = str(int(time.time() * 1000000))[-10:]
            return f"{batch_id[:8]}-{index:04d}-{timestamp}"

        # Upload File to Snowflake Stage. A failure here must not stop the local
        # save below, so remember it and fail the command at the end.
        snowflake_ok = False
        try:
            # Connect to Snowflake
            sf.connect()

            # Ensure the file exists
            if not os.path.exists(filepath):
                raise FileNotFoundError(f"File not found: {filepath}")

            # Upload to stage - use absolute path
            stage = "@scrapped_jobs"
            abs_filepath = os.path.abspath(filepath).replace('\\', '/')
            put_command = f"PUT 'file://{abs_filepath}' {stage} AUTO_COMPRESS=FALSE OVERWRITE=TRUE"

            results = sf.execute_query(put_command)

            # Check upload results
            upload_success = False
            for r in results:
                # Check if upload was successful (status is typically in the result tuple)
                if r and len(r) > 6 and r[6] == 'UPLOADED':
                    self.stdout.write(f'Uploaded file to snowflake stage: {filename}')
                    upload_success = True

            # If upload successful, call the stored procedure
            if upload_success:
                # Call stored procedure with the uploaded filename
                sp_call = f"CALL ITAS.DEV.SP_ETL_JOBS_PIPELINE('@scrapped_jobs/{filename}')"
                sp_results = sf.execute_query(sp_call)
                # The procedure reports errors in its return value instead of raising
                sp_message = str(sp_results[0][0]) if sp_results else 'no result returned'
                if sp_message.startswith('SUCCESS'):
                    snowflake_ok = True
                    self.stdout.write(self.style.SUCCESS(f'ETL pipeline executed successfully: {sp_message}'))
                else:
                    self.stderr.write(self.style.ERROR(f'ETL pipeline failed: {sp_message}'))
            else:
                self.stderr.write(
                    self.style.WARNING('Upload did not complete successfully, skipping pipeline execution'))

        except FileNotFoundError as fe:
            self.stderr.write(self.style.ERROR(f'File error: {fe}'))
        except Exception as e:
            self.stderr.write(self.style.ERROR(f'Snowflake operation error: {e}'))
            import traceback
            self.stderr.write(traceback.format_exc())
        finally:
            sf.close()

        for index, row in jobs_df.iterrows():
            try:
                # Check if job already exists (by job_url to avoid duplicates)
                job_url = field_str(row, 'job_url')
                existing = Jobs.objects.filter(job_url=job_url).first() if job_url else None
                if existing:
                    # Still listed: refresh it, but never replace a value with a blank
                    for name in ('title', 'company', 'location', 'date_posted', 'job_type', 'job_url_direct',
                                 'min_amount', 'max_amount', 'currency', 'description'):
                        value = field_str(row, name)
                        if value:
                            setattr(existing, name, value)
                    existing.jobs_scraped_at = scraped_at
                    existing.batch_id = batch_id
                    existing.save()
                    refreshed_count += 1
                    continue

                # Create Jobs object with transaction per record
                with transaction.atomic():
                    Jobs.objects.create(
                        id=generate_job_id(row, index),
                        site=field_str(row, 'site'),
                        job_url=job_url,
                        job_url_direct=field_str(row, 'job_url_direct'),
                        title=field_str(row, 'title'),
                        company=field_str(row, 'company'),
                        location=field_str(row, 'location'),
                        date_posted=field_str(row, 'date_posted'),
                        job_type=field_str(row, 'job_type'),
                        salary_source=field_str(row, 'salary_source'),
                        interval=field_str(row, 'interval'),
                        min_amount=field_str(row, 'min_amount'),
                        max_amount=field_str(row, 'max_amount'),
                        currency=field_str(row, 'currency'),
                        is_remote=field_str(row, 'is_remote'),
                        job_level=field_str(row, 'job_level'),
                        job_function=field_str(row, 'job_function'),
                        listing_type=field_str(row, 'listing_type'),
                        emails=field_str(row, 'emails'),
                        description=field_str(row, 'description'),
                        company_industry=field_str(row, 'company_industry'),
                        company_url=field_str(row, 'company_url'),
                        company_logo=field_str(row, 'company_logo'),
                        company_url_direct=field_str(row, 'company_url_direct'),
                        company_addresses=field_str(row, 'company_addresses'),
                        company_num_employees=field_str(row, 'company_num_employees'),
                        company_revenue=field_str(row, 'company_revenue'),
                        company_description=field_str(row, 'company_description'),
                        skills=field_str(row, 'skills'),
                        experience_range=field_str(row, 'experience_range'),
                        company_rating=field_str(row, 'company_rating'),
                        company_reviews_count=field_str(row, 'company_reviews_count'),
                        vacancy_count=field_str(row, 'vacancy_count'),
                        work_from_home_type=field_str(row, 'work_from_home_type'),
                        jobs_scraped_at=scraped_at,
                        batch_id=batch_id,
                    )
                created_count += 1

            except Exception as e:
                error_count += 1
                self.stderr.write(f"Error creating job (row {index}): {e}")

        # Summary
        self.stdout.write(self.style.SUCCESS(
            f'\n=== Scraping Summary ===\n'
            f'Total scraped: {len(jobs_df)}\n'
            f'Created: {created_count}\n'
            f'Refreshed (already known): {refreshed_count}\n'
            f'Errors: {error_count}\n'
            f'Batch ID: {batch_id}\n'
        ))

        if not snowflake_ok:
            raise CommandError(f'Snowflake load failed for {filename}; see errors above.')
