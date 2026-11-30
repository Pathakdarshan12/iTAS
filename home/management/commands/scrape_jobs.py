import csv
import os
import uuid
import hashlib
import time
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


class Command(BaseCommand):
    help = 'Scrapes job data and saves it to the database'

    def handle(self, *args, **options):
        # Fixed parameters
        search_term = 'data engineer'
        location = 'Pune, Maharashtra, India'
        results_wanted = 10000

        # Generate batch ID for this scraping session
        batch_id = str(uuid.uuid4())
        scraped_at = datetime.now().isoformat()

        self.stdout.write(f'Starting job scraping for: {search_term}')

        # Create the output folder first so a path problem can't discard a finished scrape
        output_dir = os.path.join(settings.BASE_DIR, 'scrapped_jobs')
        os.makedirs(output_dir, exist_ok=True)

        # Scrape jobs
        try:
            jobs_df = scrape_jobs(
                site_name=["indeed", "linkedin", "google"],
                search_term=search_term,
                google_search_term=f"{search_term} jobs near Pune, Maharashtra",
                location=location,
                results_wanted=results_wanted,
                hours_old=24,
                country_indeed='India',
                linkedin_fetch_description = True,
            )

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
            self.stderr.write(self.style.ERROR(f'Error during scraping: {e}'))
            return

        # Save to database
        created_count = 0
        skipped_count = 0
        error_count = 0

        # Column sizes come from the model so the two can't drift apart
        max_lengths = {f.name: f.max_length for f in Jobs._meta.concrete_fields}

        def field_str(row, name):
            """Return the row's value as text that fits the model column."""
            value = row.get(name)
            if value is None or (isinstance(value, float) and value != value):  # Check for NaN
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
                if job_url and Jobs.objects.filter(job_url=job_url).exists():
                    skipped_count += 1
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
            f'Skipped (duplicates): {skipped_count}\n'
            f'Errors: {error_count}\n'
            f'Batch ID: {batch_id}\n'
        ))

        if not snowflake_ok:
            raise CommandError(f'Snowflake load failed for {filename}; see errors above.')
