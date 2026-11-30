from django.shortcuts import render
from datetime import date, timedelta

from django.db.models import F, Q, Value
from django.db.models.functions import Coalesce, NullIf, Substr
from django.shortcuts import get_object_or_404
from django.utils import timezone
from django.utils.http import url_has_allowed_host_and_scheme
from home.models import Jobs, JobTracker
from django.shortcuts import render, redirect
from django.contrib.auth.views import LoginView, PasswordResetView, PasswordChangeView, PasswordResetConfirmView
from admin_material.forms import RegistrationForm, LoginForm, UserPasswordResetForm, UserSetPasswordForm, UserPasswordChangeForm
from django.contrib.auth import logout
from django.contrib.auth.decorators import login_required
from django.core.paginator import Paginator
from django.views.decorators.http import require_POST

JOBS_PER_PAGE = 50

# Filter choices for the jobs page: value -> label
AGE_CHOICES = {'1': 'Last 24 hours', '7': 'Last 7 days', '30': 'Last 30 days', '90': 'Last 90 days', 'all': 'Any time'}
STATUS_CHOICES = {'': 'All jobs', 'new': 'Not applied', 'saved': 'Saved', 'applied': 'Applied'}
DEFAULT_AGE = '30'


# Pages
def index(request):
  return render(request, 'pages/index.html', { 'segment': 'index' })

@login_required
def resume_analyzer(request):
  return render(request, 'pages/resume_analyzer.html', { 'segment': 'resume_analyzer' })

@login_required
def job_search(request):
  query = request.GET.get('q', '').strip()[:200]
  site = request.GET.get('site', '')
  status = request.GET.get('status', '')
  if status not in STATUS_CHOICES:
    status = ''
  # Saved and applied jobs stay visible however old they are, unless an age is chosen
  age = request.GET.get('age', '')
  if age not in AGE_CHOICES:
    age = 'all' if status in ('saved', 'applied') else DEFAULT_AGE

  jobs = Jobs.objects.only('title', 'company', 'location', 'site', 'job_url', 'job_url_direct',
                           'date_posted', 'jobs_scraped_at')
  for word in query.split()[:10]:
    jobs = jobs.filter(Q(title__icontains=word) | Q(company__icontains=word) | Q(location__icontains=word))
  if site:
    jobs = jobs.filter(site=site)
  # Boards don't always give a posting date; then the day it was scraped stands in.
  # Both are ISO text, so they sort and compare as strings.
  jobs = jobs.annotate(listed_on=Coalesce(NullIf(F('date_posted'), Value('')), Substr('jobs_scraped_at', 1, 10)))
  if age != 'all':
    jobs = jobs.filter(listed_on__gte=(date.today() - timedelta(days=int(age))).isoformat())
  mine = JobTracker.objects.filter(user=request.user)
  applied = mine.filter(applied_at__isnull=False).values('job_id')
  if status == 'saved':
    jobs = jobs.filter(pk__in=mine.filter(saved_at__isnull=False).values('job_id'))
  elif status == 'applied':
    jobs = jobs.filter(pk__in=applied)
  elif status == 'new':
    jobs = jobs.exclude(pk__in=applied)

  # id breaks ties: every job in a batch shares the same jobs_scraped_at
  jobs = jobs.order_by('-listed_on', '-jobs_scraped_at', 'id')
  page = Paginator(jobs, JOBS_PER_PAGE).get_page(request.GET.get('page'))
  trackers = {t.job_id: t for t in mine.filter(job__in=[job.pk for job in page])}
  for job in page:
    job.tracker = trackers.get(job.pk)

  params = request.GET.copy()
  params.pop('page', None)
  return render(request, 'pages/job_search.html', {
    'segment': 'job_search', 'jobs': page, 'query': query, 'site': site, 'status': status, 'age': age,
    'sites': Jobs.objects.exclude(site='').order_by('site').values_list('site', flat=True).distinct(),
    'age_choices': AGE_CHOICES.items(), 'status_choices': STATUS_CHOICES.items(),
    'filters': params.urlencode(),
  })

@login_required
@require_POST
def job_track(request):
  changes = {
    'save': ('saved_at', True), 'unsave': ('saved_at', False),
    'applied': ('applied_at', True), 'unapplied': ('applied_at', False),
  }
  change = changes.get(request.POST.get('action'))
  if change:
    field, on = change
    job = get_object_or_404(Jobs, pk=request.POST.get('job', ''))
    tracker, _ = JobTracker.objects.get_or_create(user=request.user, job=job)
    # Keep the first date if the button is pressed twice
    if on != bool(getattr(tracker, field)):
      setattr(tracker, field, timezone.now() if on else None)
      tracker.save(update_fields=[field])
  target = request.POST.get('next', '')
  if not url_has_allowed_host_and_scheme(target, {request.get_host()}, require_https=request.is_secure()):
    target = '/job_search/'
  return redirect(target)

@login_required
def notification(request):
  return render(request, 'pages/notifications.html', { 'segment': 'notification' })

@login_required
def profile(request):
  return render(request, 'pages/profile.html', { 'segment': 'profile' })

@login_required
def personal_info(request):
  return render(request, 'pages/personal_info.html', { 'segment': 'personal_info' })


# Authentication
class UserLoginView(LoginView):
  template_name = 'accounts/login.html'
  form_class = LoginForm

def register(request):
  if request.method == 'POST':
    form = RegistrationForm(request.POST)
    if form.is_valid():
      form.save()
      print('Account created successfully!')
      return redirect('/accounts/login/')
    else:
      print("Register failed!")
  else:
    form = RegistrationForm()

  context = { 'form': form }
  return render(request, 'accounts/register.html', context)

@require_POST
def logout_view(request):
  logout(request)
  return redirect('/accounts/login/')

class UserPasswordResetView(PasswordResetView):
  template_name = 'accounts/password_reset.html'
  form_class = UserPasswordResetForm

class UserPasswordResetConfirmView(PasswordResetConfirmView):
  template_name = 'accounts/password_reset_confirm.html'
  form_class = UserSetPasswordForm

class UserPasswordChangeView(PasswordChangeView):
  template_name = 'accounts/password_change.html'
  form_class = UserPasswordChangeForm

