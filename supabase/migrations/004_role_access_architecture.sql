-- MĪZĀN permanent-role and verified-authority architecture.
-- Run after 001_mizan_platform.sql, 002_working_backend.sql and
-- 003_content_study_and_market.sql.
-- This migration is idempotent and may be run again safely.

create extension if not exists pgcrypto;

alter table public.qazis
  add column if not exists user_id uuid unique references auth.users(id) on delete set null;

create table if not exists public.role_assignments (
  user_id uuid primary key references auth.users(id) on delete cascade,
  primary_role text not null check (primary_role in (
    'Individual', 'Family Representative', 'Business Owner',
    'Beneficiary Applicant', 'Scholar', 'Qazi',
    'Verified Organisation', 'Professional Advisor', 'Super Admin'
  )),
  status text not null check (status in (
    'active', 'pending', 'verified', 'rejected', 'suspended'
  )),
  verified_at timestamptz,
  verified_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.verification_applications (
  id uuid primary key default gen_random_uuid(),
  applicant_id uuid not null references auth.users(id) on delete cascade,
  requested_role text not null check (requested_role in (
    'Beneficiary Applicant', 'Scholar', 'Qazi',
    'Verified Organisation', 'Professional Advisor'
  )),
  status text not null default 'pending' check (status in (
    'pending', 'approved', 'rejected', 'withdrawn'
  )),
  application_data jsonb not null default '{}'::jsonb,
  reviewer_id uuid references auth.users(id) on delete set null,
  reviewer_note text,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (applicant_id, requested_role)
);

create table if not exists public.organisations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  organisation_type text not null default 'Zakat organisation',
  region text,
  verification_status text not null default 'pending' check (
    verification_status in ('pending', 'verified', 'rejected', 'suspended')
  ),
  created_by uuid not null references auth.users(id) on delete restrict,
  verified_by uuid references auth.users(id) on delete set null,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.organisation_members (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid not null references public.organisations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  staff_permission text not null default 'viewer' check (
    staff_permission in ('owner', 'manager', 'verifier', 'distributor', 'viewer')
  ),
  active boolean not null default true,
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organisation_id, user_id)
);

create table if not exists public.case_collaborators (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  collaborator_id uuid not null references auth.users(id) on delete cascade,
  collaborator_role text not null check (
    collaborator_role in ('Professional Advisor', 'Qazi')
  ),
  allowed_actions text[] not null default array['read', 'comment']::text[],
  consent_granted_at timestamptz not null,
  expires_at timestamptz,
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (case_id, collaborator_id)
);

create table if not exists public.review_assignments (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  qazi_id uuid not null references auth.users(id) on delete restrict,
  assigned_by uuid references auth.users(id) on delete set null,
  owner_consent_at timestamptz not null,
  status text not null default 'assigned' check (status in (
    'assigned', 'in_review', 'changes_requested',
    'approved', 'disputed', 'closed'
  )),
  decision_note text,
  signed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (case_id, qazi_id)
);

create table if not exists public.question_assignments (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.masala_questions(id) on delete cascade,
  scholar_id uuid not null references auth.users(id) on delete restrict,
  assigned_by uuid references auth.users(id) on delete set null,
  status text not null default 'assigned' check (
    status in ('assigned', 'drafting', 'answered', 'referred', 'closed')
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (question_id, scholar_id)
);

create table if not exists public.beneficiary_applications (
  id uuid primary key default gen_random_uuid(),
  applicant_id uuid not null unique references auth.users(id) on delete cascade,
  status text not null default 'draft' check (status in (
    'draft', 'submitted', 'under_review', 'more_information',
    'approved', 'declined', 'closed'
  )),
  eligibility_data jsonb not null default '{}'::jsonb,
  consent_granted_at timestamptz,
  submitted_at timestamptz,
  review_note text,
  reviewed_at timestamptz,
  reviewed_by_organisation uuid references public.organisations(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.beneficiary_applications
  add column if not exists review_note text;
alter table public.beneficiary_applications
  add column if not exists reviewed_at timestamptz;
alter table public.beneficiary_applications
  add column if not exists reviewed_by_organisation uuid
  references public.organisations(id) on delete set null;

create table if not exists public.beneficiary_assignments (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.beneficiary_applications(id) on delete cascade,
  organisation_id uuid not null references public.organisations(id) on delete restrict,
  assigned_by uuid references auth.users(id) on delete set null,
  status text not null default 'assigned' check (
    status in ('assigned', 'in_review', 'completed', 'closed')
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (application_id, organisation_id)
);

create table if not exists public.documents (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  case_id uuid references public.cases(id) on delete cascade,
  title text not null,
  document_type text not null,
  storage_path text,
  sharing_scope text not null default 'private' check (
    sharing_scope in ('private', 'case_collaborators', 'assigned_reviewer')
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text not null,
  category text not null default 'workspace',
  href text,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_type text not null,
  target_id uuid,
  reason text,
  event_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.support_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  subject text not null,
  message text not null,
  status text not null default 'open' check (
    status in ('open', 'in_progress', 'resolved', 'closed')
  ),
  admin_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists verification_applications_status_idx
  on public.verification_applications(status, created_at desc);
create index if not exists review_assignments_qazi_idx
  on public.review_assignments(qazi_id, status, created_at desc);
create index if not exists question_assignments_scholar_idx
  on public.question_assignments(scholar_id, status, created_at desc);
create index if not exists beneficiary_assignments_org_idx
  on public.beneficiary_assignments(organisation_id, status);
create index if not exists documents_owner_idx
  on public.documents(owner_id, created_at desc);
create index if not exists notifications_user_idx
  on public.notifications(user_id, read_at, created_at desc);
create index if not exists audit_events_target_idx
  on public.audit_events(target_type, target_id, created_at desc);
create index if not exists support_requests_user_idx
  on public.support_requests(user_id, status, created_at desc);

insert into storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
)
values (
  'mizan-private',
  'mizan-private',
  false,
  10485760,
  array[
    'application/pdf', 'image/jpeg', 'image/png',
    'image/webp', 'text/plain'
  ]::text[]
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.claim_primary_role(requested_role text)
returns public.role_assignments
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing public.role_assignments;
  next_status text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if requested_role not in (
    'Individual', 'Family Representative', 'Business Owner',
    'Beneficiary Applicant', 'Scholar', 'Qazi',
    'Verified Organisation', 'Professional Advisor'
  ) then
    raise exception 'This role cannot be selected publicly';
  end if;

  select *
  into existing
  from public.role_assignments
  where user_id = auth.uid();

  if found then
    if existing.primary_role <> requested_role then
      raise exception 'The permanent role has already been selected';
    end if;
    return existing;
  end if;

  next_status := case
    when requested_role in (
      'Individual', 'Family Representative', 'Business Owner'
    ) then 'active'
    else 'pending'
  end;

  insert into public.role_assignments(user_id, primary_role, status)
  values (auth.uid(), requested_role, next_status)
  returning * into existing;

  insert into public.audit_events(
    actor_id, action, target_type, target_id, event_data
  )
  values (
    auth.uid(),
    'role.claimed',
    'role_assignment',
    auth.uid(),
    jsonb_build_object('role', requested_role, 'status', next_status)
  );

  return existing;
end;
$$;

revoke all on function public.claim_primary_role(text) from public;
grant execute on function public.claim_primary_role(text) to authenticated;

create or replace function public.protect_permanent_profile_role()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if old.onboarding_complete
     and new.account_role is distinct from old.account_role then
    raise exception 'The permanent account role cannot be changed';
  end if;
  return new;
end;
$$;

create or replace function public.protect_permanent_role_assignment()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if new.primary_role is distinct from old.primary_role then
    raise exception 'The permanent account role cannot be changed';
  end if;
  return new;
end;
$$;

create or replace function public.is_organisation_member(
  target_organisation uuid,
  required_permissions text[] default null
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organisation_members
    where organisation_id = target_organisation
      and user_id = auth.uid()
      and active = true
      and (
        required_permissions is null
        or staff_permission = any(required_permissions)
      )
  );
$$;

revoke all on function public.is_organisation_member(uuid, text[]) from public;
grant execute on function public.is_organisation_member(uuid, text[]) to authenticated;

create or replace function public.answer_assigned_question(
  target_question uuid,
  answer_text text,
  source_lines text[],
  refer_to_qazi boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  next_status text := case when refer_to_qazi then 'referred' else 'answered' end;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if length(trim(answer_text)) < 10 then
    raise exception 'A clear answer is required';
  end if;
  if coalesce(array_length(source_lines, 1), 0) = 0 then
    raise exception 'At least one source is required';
  end if;
  if not exists (
    select 1
    from public.question_assignments
    where question_id = target_question
      and scholar_id = auth.uid()
  ) then
    raise exception 'This question is not assigned to this Scholar';
  end if;

  update public.masala_questions
  set answer_data = jsonb_build_object(
        'answer', trim(answer_text),
        'sources', to_jsonb(source_lines),
        'answered_by', auth.uid(),
        'answered_at', now()
      ),
      status = next_status
  where id = target_question;

  update public.question_assignments
  set status = next_status,
      updated_at = now()
  where question_id = target_question
    and scholar_id = auth.uid();

  insert into public.audit_events(
    actor_id, action, target_type, target_id, event_data
  )
  values (
    auth.uid(),
    'question.' || next_status,
    'masala_question',
    target_question,
    jsonb_build_object('source_count', array_length(source_lines, 1))
  );

  insert into public.notifications(user_id, title, body, category, href)
  select
    user_id,
    case
      when refer_to_qazi then 'Your question was referred'
      else 'Scholar response recorded'
    end,
    case
      when refer_to_qazi
        then 'The assigned Scholar referred this matter for Qazi review.'
      else 'A source-cited response is available in your Masā’il history.'
    end,
    'masail',
    '/masail'
  from public.masala_questions
  where id = target_question;
end;
$$;

revoke all on function public.answer_assigned_question(
  uuid, text, text[], boolean
) from public;
grant execute on function public.answer_assigned_question(
  uuid, text, text[], boolean
) to authenticated;

create or replace function public.decide_case_review(
  target_assignment uuid,
  target_case uuid,
  decision text,
  decision_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if decision not in ('approved', 'changes_requested', 'disputed') then
    raise exception 'Invalid review decision';
  end if;
  if length(trim(decision_reason)) < 10 then
    raise exception 'A recorded decision reason is required';
  end if;
  if not exists (
    select 1
    from public.review_assignments
    where id = target_assignment
      and case_id = target_case
      and qazi_id = auth.uid()
  ) then
    raise exception 'This case is not assigned to this Qazi';
  end if;

  update public.review_assignments
  set status = decision,
      decision_note = trim(decision_reason),
      signed_at = case when decision = 'approved' then now() else null end,
      updated_at = now()
  where id = target_assignment
    and case_id = target_case
    and qazi_id = auth.uid();

  update public.cases
  set verification_status = decision,
      reviewer_note = trim(decision_reason),
      updated_at = now()
  where id = target_case;

  insert into public.audit_events(
    actor_id, action, target_type, target_id, reason, event_data
  )
  values (
    auth.uid(),
    'case.review_decided',
    'case',
    target_case,
    trim(decision_reason),
    jsonb_build_object(
      'decision', decision,
      'assignment_id', target_assignment
    )
  );

  insert into public.notifications(user_id, title, body, category, href)
  select
    user_id,
    'Qazi review decision recorded',
    'Your ' || case_type || ' case is now marked '
      || replace(decision, '_', ' ') || '.',
    'review',
    case
      when case_type = 'zakat' then '/zakat?case=' || id::text
      else '/faraid?case=' || id::text
    end
  from public.cases
  where id = target_case;
end;
$$;

revoke all on function public.decide_case_review(
  uuid, uuid, text, text
) from public;
grant execute on function public.decide_case_review(
  uuid, uuid, text, text
) to authenticated;

create or replace function public.review_beneficiary_application(
  target_application uuid,
  target_organisation uuid,
  next_status text,
  decision_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if next_status not in (
    'under_review', 'more_information', 'approved', 'declined', 'closed'
  ) then
    raise exception 'Invalid application status';
  end if;
  if length(trim(decision_reason)) < 10 then
    raise exception 'A recorded review note is required';
  end if;
  if not public.is_organisation_member(
    target_organisation,
    array['owner', 'manager', 'verifier']::text[]
  ) then
    raise exception 'Verified organisation authority is required';
  end if;
  if not exists (
    select 1
    from public.beneficiary_assignments
    where application_id = target_application
      and organisation_id = target_organisation
  ) then
    raise exception 'This application is not assigned to this organisation';
  end if;

  update public.beneficiary_applications
  set status = next_status,
      review_note = trim(decision_reason),
      reviewed_at = now(),
      reviewed_by_organisation = target_organisation,
      updated_at = now()
  where id = target_application;

  update public.beneficiary_assignments
  set status = case
        when next_status in ('approved', 'declined', 'closed')
          then 'completed'
        else 'in_review'
      end,
      updated_at = now()
  where application_id = target_application
    and organisation_id = target_organisation;

  insert into public.audit_events(
    actor_id, action, target_type, target_id, reason, event_data
  )
  values (
    auth.uid(),
    'beneficiary.reviewed',
    'beneficiary_application',
    target_application,
    trim(decision_reason),
    jsonb_build_object(
      'status', next_status,
      'organisation_id', target_organisation
    )
  );

  insert into public.notifications(user_id, title, body, category, href)
  select
    applicant_id,
    'Assistance application updated',
    'Your application status is now '
      || replace(next_status, '_', ' ') || '.',
    'beneficiary',
    '/beneficiary'
  from public.beneficiary_applications
  where id = target_application;
end;
$$;

revoke all on function public.review_beneficiary_application(
  uuid, uuid, text, text
) from public;
grant execute on function public.review_beneficiary_application(
  uuid, uuid, text, text
) to authenticated;

create or replace function public.update_qazi_appointment(
  target_appointment uuid,
  next_status text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  appointment_owner uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if next_status not in ('confirmed', 'completed') then
    raise exception 'Invalid appointment status';
  end if;

  select public.appointments.user_id
  into appointment_owner
  from public.appointments
  join public.qazis
    on public.qazis.id = public.appointments.qazi_id
  where public.appointments.id = target_appointment
    and public.qazis.user_id = auth.uid()
    and public.qazis.verification_status = 'verified';

  if appointment_owner is null then
    raise exception 'This appointment does not belong to this Qazi';
  end if;

  update public.appointments
  set status = next_status,
      updated_at = now()
  where id = target_appointment;

  insert into public.notifications(user_id, title, body, category, href)
  values (
    appointment_owner,
    'Consultation ' || next_status,
    'Your requested Qazi consultation is now ' || next_status || '.',
    'appointment',
    '/qazi'
  );

  insert into public.audit_events(
    actor_id, action, target_type, target_id
  )
  values (
    auth.uid(),
    'appointment.' || next_status,
    'appointment',
    target_appointment
  );
end;
$$;

revoke all on function public.update_qazi_appointment(uuid, text) from public;
grant execute on function public.update_qazi_appointment(uuid, text) to authenticated;

create or replace function public.admin_decide_verification(
  target_application uuid,
  decision text,
  decision_note text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  application_record public.verification_applications;
begin
  if not public.is_super_admin() then
    raise exception 'Super Admin authority required';
  end if;
  if decision not in ('approved', 'rejected') then
    raise exception 'Invalid verification decision';
  end if;
  if length(trim(decision_note)) < 10 then
    raise exception 'A recorded decision reason is required';
  end if;

  select * into application_record
  from public.verification_applications
  where id = target_application and status = 'pending'
  for update;

  if not found then
    raise exception 'Pending verification application not found';
  end if;
  if application_record.applicant_id = auth.uid() then
    raise exception 'A Super Admin cannot approve their own privileged authority';
  end if;

  update public.verification_applications
  set status = decision,
      reviewer_id = auth.uid(),
      reviewer_note = trim(decision_note),
      decided_at = now(),
      updated_at = now()
  where id = target_application;

  update public.role_assignments
  set status = case when decision = 'approved' then 'verified' else 'rejected' end,
      verified_at = case when decision = 'approved' then now() else null end,
      verified_by = auth.uid(),
      updated_at = now()
  where user_id = application_record.applicant_id
    and primary_role = application_record.requested_role;

  insert into public.audit_events(
    actor_id, action, target_type, target_id, reason, event_data
  )
  values (
    auth.uid(),
    'verification.' || decision,
    'verification_application',
    target_application,
    trim(decision_note),
    jsonb_build_object(
      'applicant_id', application_record.applicant_id,
      'requested_role', application_record.requested_role
    )
  );
end;
$$;

revoke all on function public.admin_decide_verification(
  uuid, text, text
) from public;
grant execute on function public.admin_decide_verification(
  uuid, text, text
) to authenticated;

create or replace function public.admin_set_account_status(
  target_user uuid,
  next_status text,
  reason_text text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  previous_status text;
begin
  if not public.is_super_admin() then
    raise exception 'Super Admin authority required';
  end if;
  if target_user = auth.uid() then
    raise exception 'Use another audited administrator to change your account status';
  end if;
  if next_status not in ('active', 'verified', 'rejected', 'suspended') then
    raise exception 'Invalid account status';
  end if;
  if length(trim(reason_text)) < 10 then
    raise exception 'A recorded reason is required';
  end if;

  select status into previous_status
  from public.role_assignments
  where user_id = target_user
  for update;

  if previous_status is null then
    raise exception 'Role assignment not found';
  end if;

  update public.role_assignments
  set status = next_status,
      updated_at = now()
  where user_id = target_user;

  insert into public.audit_events(
    actor_id, action, target_type, target_id, reason, event_data
  )
  values (
    auth.uid(),
    'account.status_changed',
    'role_assignment',
    target_user,
    trim(reason_text),
    jsonb_build_object(
      'previous_status', previous_status,
      'next_status', next_status
    )
  );

  insert into public.notifications(
    user_id, title, body, category, href
  )
  values (
    target_user,
    'Account authority status changed',
    'Your platform authority is now ' || next_status || '.',
    'security',
    '/role'
  );
end;
$$;

revoke all on function public.admin_set_account_status(
  uuid, text, text
) from public;
grant execute on function public.admin_set_account_status(
  uuid, text, text
) to authenticated;

create or replace function public.notify_verification_decision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from new.status
     and new.status in ('approved', 'rejected') then
    insert into public.notifications(
      user_id, title, body, category, href
    )
    values (
      new.applicant_id,
      'Role verification ' || new.status,
      coalesce(
        new.reviewer_note,
        'A Super Admin recorded a verification decision.'
      ),
      'verification',
      '/role'
    );
  end if;
  return new;
end;
$$;

create or replace function public.notify_new_assignment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'review_assignments' then
    insert into public.notifications(
      user_id, title, body, category, href
    )
    values (
      new.qazi_id,
      'New Qazi review assigned',
      'A consented case is ready in your protected review queue.',
      'review',
      '/qazi'
    );
  elsif tg_table_name = 'question_assignments' then
    insert into public.notifications(
      user_id, title, body, category, href
    )
    values (
      new.scholar_id,
      'New Masā’il question assigned',
      'A private question is ready in your Scholar workspace.',
      'masail',
      '/scholar'
    );
  elsif tg_table_name = 'beneficiary_assignments' then
    insert into public.notifications(
      user_id, title, body, category, href
    )
    select
      applicant_id,
      'Application assigned for review',
      'A verified organisation received your consented application.',
      'beneficiary',
      '/beneficiary'
    from public.beneficiary_applications
    where id = new.application_id;

    insert into public.notifications(
      user_id, title, body, category, href
    )
    select
      user_id,
      'New beneficiary application assigned',
      'A private application is ready in the organisation workspace.',
      'beneficiary',
      '/organisation'
    from public.organisation_members
    where organisation_id = new.organisation_id
      and active = true;
  end if;
  return new;
end;
$$;

create or replace function public.grant_appointment_case_access()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_qazi uuid;
begin
  select user_id
  into target_qazi
  from public.qazis
  where id = new.qazi_id
    and verification_status = 'verified';

  if target_qazi is not null then
    insert into public.notifications(
      user_id, title, body, category, href
    )
    values (
      target_qazi,
      'New consultation request',
      'A user requested a consultation through your verified profile.',
      'appointment',
      '/qazi'
    );
  end if;

  if new.case_id is not null
     and new.share_consent
     and target_qazi is not null then
    insert into public.case_collaborators(
      case_id,
      collaborator_id,
      collaborator_role,
      allowed_actions,
      consent_granted_at,
      created_by
    )
    values (
      new.case_id,
      target_qazi,
      'Qazi',
      array['read', 'comment']::text[],
      now(),
      new.user_id
    )
    on conflict (case_id, collaborator_id) do update
    set consent_granted_at = excluded.consent_granted_at,
        allowed_actions = excluded.allowed_actions,
        expires_at = null;
  end if;
  return new;
end;
$$;

update public.profiles
set account_role = case lower(account_role)
  when 'individual' then 'Individual'
  when 'family representative' then 'Family Representative'
  when 'business owner' then 'Business Owner'
  when 'beneficiary applicant' then 'Beneficiary Applicant'
  when 'scholar / qazi' then 'Scholar'
  when 'scholar' then 'Scholar'
  when 'qazi' then 'Qazi'
  when 'mahallu / institution' then 'Verified Organisation'
  when 'verified organisation' then 'Verified Organisation'
  when 'professional advisor' then 'Professional Advisor'
  when 'student' then 'Individual'
  else 'Individual'
end
where account_role not in (
  'Individual', 'Family Representative', 'Business Owner',
  'Beneficiary Applicant', 'Scholar', 'Qazi',
  'Verified Organisation', 'Professional Advisor', 'Super Admin'
);

drop trigger if exists profiles_protect_permanent_role on public.profiles;
create trigger profiles_protect_permanent_role
before update on public.profiles
for each row execute function public.protect_permanent_profile_role();

insert into public.role_assignments(user_id, primary_role, status)
select
  id,
  account_role,
  case
    when account_role in (
      'Individual', 'Family Representative', 'Business Owner'
    ) then 'active'
    else 'pending'
  end
from public.profiles
where onboarding_complete = true
on conflict (user_id) do nothing;

insert into public.role_assignments(
  user_id, primary_role, status, verified_at
)
select user_id, 'Super Admin', 'verified', now()
from public.platform_admins
where active = true
on conflict (user_id) do update
set primary_role = 'Super Admin',
    status = 'verified',
    verified_at = coalesce(
      public.role_assignments.verified_at,
      now()
    );

alter table public.role_assignments enable row level security;
alter table public.verification_applications enable row level security;
alter table public.organisations enable row level security;
alter table public.organisation_members enable row level security;
alter table public.case_collaborators enable row level security;
alter table public.review_assignments enable row level security;
alter table public.question_assignments enable row level security;
alter table public.beneficiary_applications enable row level security;
alter table public.beneficiary_assignments enable row level security;
alter table public.documents enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_events enable row level security;
alter table public.support_requests enable row level security;

drop policy if exists "own role read" on public.role_assignments;
create policy "own role read"
on public.role_assignments for select
using (user_id = auth.uid() or public.is_super_admin());

drop policy if exists "admin role update" on public.role_assignments;
create policy "admin role update"
on public.role_assignments for update
using (public.is_super_admin())
with check (public.is_super_admin());

drop policy if exists "own verification application read"
  on public.verification_applications;
create policy "own verification application read"
on public.verification_applications for select
using (applicant_id = auth.uid() or public.is_super_admin());

drop policy if exists "own verification application create"
  on public.verification_applications;
create policy "own verification application create"
on public.verification_applications for insert
with check (applicant_id = auth.uid() and status = 'pending');

drop policy if exists "own verification application update"
  on public.verification_applications;
create policy "own verification application update"
on public.verification_applications for update
using (
  (applicant_id = auth.uid() and status = 'pending')
  or public.is_super_admin()
)
with check (
  (applicant_id = auth.uid() and status in ('pending', 'withdrawn'))
  or public.is_super_admin()
);

drop policy if exists "admin profiles oversight" on public.profiles;
create policy "admin profiles oversight"
on public.profiles for select
using (public.is_super_admin());

drop policy if exists "verified organisations directory"
  on public.organisations;
create policy "verified organisations directory"
on public.organisations for select
using (
  verification_status = 'verified'
  or created_by = auth.uid()
  or public.is_super_admin()
);

drop policy if exists "organisation applicant create"
  on public.organisations;
create policy "organisation applicant create"
on public.organisations for insert
with check (
  created_by = auth.uid()
  or public.is_super_admin()
);

drop policy if exists "admin organisation update"
  on public.organisations;
create policy "admin organisation update"
on public.organisations for update
using (public.is_super_admin())
with check (public.is_super_admin());

drop policy if exists "scoped organisation members read"
  on public.organisation_members;
create policy "scoped organisation members read"
on public.organisation_members for select
using (
  user_id = auth.uid()
  or public.is_super_admin()
  or public.is_organisation_member(organisation_id)
);

drop policy if exists "organisation managers manage members"
  on public.organisation_members;
create policy "organisation managers manage members"
on public.organisation_members for all
using (
  public.is_super_admin()
  or public.is_organisation_member(
    organisation_id,
    array['owner', 'manager']::text[]
  )
)
with check (
  public.is_super_admin()
  or public.is_organisation_member(
    organisation_id,
    array['owner', 'manager']::text[]
  )
);

drop policy if exists "admin qazi directory manage" on public.qazis;
create policy "admin qazi directory manage"
on public.qazis for all
using (public.is_super_admin())
with check (public.is_super_admin());

drop policy if exists "assigned qazi appointments read"
  on public.appointments;
create policy "assigned qazi appointments read"
on public.appointments for select
using (
  public.is_super_admin()
  or exists (
    select 1
    from public.qazis
    where public.qazis.id = public.appointments.qazi_id
      and public.qazis.user_id = auth.uid()
      and public.qazis.verification_status = 'verified'
  )
);

drop policy if exists "case parties read collaborators"
  on public.case_collaborators;
create policy "case parties read collaborators"
on public.case_collaborators for select
using (
  collaborator_id = auth.uid()
  or public.is_super_admin()
  or exists (
    select 1
    from public.cases
    where public.cases.id = public.case_collaborators.case_id
      and public.cases.user_id = auth.uid()
  )
);

drop policy if exists "case owner creates collaborator"
  on public.case_collaborators;
create policy "case owner creates collaborator"
on public.case_collaborators for insert
with check (
  created_by = auth.uid()
  and consent_granted_at is not null
  and exists (
    select 1
    from public.cases
    where public.cases.id = public.case_collaborators.case_id
      and public.cases.user_id = auth.uid()
  )
);

drop policy if exists "case owner removes collaborator"
  on public.case_collaborators;
create policy "case owner removes collaborator"
on public.case_collaborators for delete
using (
  public.is_super_admin()
  or exists (
    select 1
    from public.cases
    where public.cases.id = public.case_collaborators.case_id
      and public.cases.user_id = auth.uid()
  )
);

drop policy if exists "assigned qazi review read"
  on public.review_assignments;
create policy "assigned qazi review read"
on public.review_assignments for select
using (
  qazi_id = auth.uid()
  or public.is_super_admin()
  or exists (
    select 1
    from public.cases
    where public.cases.id = public.review_assignments.case_id
      and public.cases.user_id = auth.uid()
  )
);

drop policy if exists "admin creates review assignment"
  on public.review_assignments;
create policy "admin creates review assignment"
on public.review_assignments for insert
with check (public.is_super_admin());

drop policy if exists "assigned qazi review update"
  on public.review_assignments;
create policy "assigned qazi review update"
on public.review_assignments for update
using (qazi_id = auth.uid() or public.is_super_admin())
with check (qazi_id = auth.uid() or public.is_super_admin());

drop policy if exists "assigned case read" on public.cases;
create policy "assigned case read"
on public.cases for select
using (
  exists (
    select 1
    from public.review_assignments
    where public.review_assignments.case_id = public.cases.id
      and public.review_assignments.qazi_id = auth.uid()
  )
  or exists (
    select 1
    from public.case_collaborators
    where public.case_collaborators.case_id = public.cases.id
      and public.case_collaborators.collaborator_id = auth.uid()
      and (
        public.case_collaborators.expires_at is null
        or public.case_collaborators.expires_at > now()
      )
  )
  or public.is_super_admin()
);

drop policy if exists "assigned scholar questions read"
  on public.question_assignments;
create policy "assigned scholar questions read"
on public.question_assignments for select
using (scholar_id = auth.uid() or public.is_super_admin());

drop policy if exists "admin assigns questions"
  on public.question_assignments;
create policy "admin assigns questions"
on public.question_assignments for insert
with check (public.is_super_admin());

drop policy if exists "assigned scholar updates assignment"
  on public.question_assignments;
create policy "assigned scholar updates assignment"
on public.question_assignments for update
using (scholar_id = auth.uid() or public.is_super_admin())
with check (scholar_id = auth.uid() or public.is_super_admin());

drop policy if exists "assigned scholar question read"
  on public.masala_questions;
create policy "assigned scholar question read"
on public.masala_questions for select
using (
  exists (
    select 1
    from public.question_assignments
    where public.question_assignments.question_id =
          public.masala_questions.id
      and public.question_assignments.scholar_id = auth.uid()
  )
  or public.is_super_admin()
);

drop policy if exists "beneficiary application scoped read"
  on public.beneficiary_applications;
create policy "beneficiary application scoped read"
on public.beneficiary_applications for select
using (
  applicant_id = auth.uid()
  or public.is_super_admin()
  or exists (
    select 1
    from public.beneficiary_assignments
    join public.organisation_members
      on public.organisation_members.organisation_id =
         public.beneficiary_assignments.organisation_id
    where public.beneficiary_assignments.application_id =
          public.beneficiary_applications.id
      and public.organisation_members.user_id = auth.uid()
      and public.organisation_members.active = true
  )
);

drop policy if exists "own beneficiary application create"
  on public.beneficiary_applications;
create policy "own beneficiary application create"
on public.beneficiary_applications for insert
with check (applicant_id = auth.uid());

drop policy if exists "beneficiary application scoped update"
  on public.beneficiary_applications;
create policy "beneficiary application scoped update"
on public.beneficiary_applications for update
using (
  (applicant_id = auth.uid() and status = 'draft')
  or public.is_super_admin()
)
with check (
  (
    applicant_id = auth.uid()
    and status in ('draft', 'submitted')
  )
  or public.is_super_admin()
);

drop policy if exists "beneficiary assignment scoped read"
  on public.beneficiary_assignments;
create policy "beneficiary assignment scoped read"
on public.beneficiary_assignments for select
using (
  public.is_super_admin()
  or exists (
    select 1
    from public.beneficiary_applications
    where public.beneficiary_applications.id =
          public.beneficiary_assignments.application_id
      and public.beneficiary_applications.applicant_id = auth.uid()
  )
  or exists (
    select 1
    from public.organisation_members
    where public.organisation_members.organisation_id =
          public.beneficiary_assignments.organisation_id
      and public.organisation_members.user_id = auth.uid()
      and public.organisation_members.active = true
  )
);

drop policy if exists "admin beneficiary assignments"
  on public.beneficiary_assignments;
create policy "admin beneficiary assignments"
on public.beneficiary_assignments for all
using (public.is_super_admin())
with check (public.is_super_admin());

drop policy if exists "documents scoped read" on public.documents;
create policy "documents scoped read"
on public.documents for select
using (
  owner_id = auth.uid()
  or public.is_super_admin()
  or (
    case_id is not null
    and sharing_scope <> 'private'
    and (
      exists (
        select 1
        from public.review_assignments
        where public.review_assignments.case_id = public.documents.case_id
          and public.review_assignments.qazi_id = auth.uid()
      )
      or exists (
        select 1
        from public.case_collaborators
        where public.case_collaborators.case_id = public.documents.case_id
          and public.case_collaborators.collaborator_id = auth.uid()
      )
    )
  )
);

drop policy if exists "own documents create" on public.documents;
create policy "own documents create"
on public.documents for insert
with check (owner_id = auth.uid());

drop policy if exists "own documents update" on public.documents;
create policy "own documents update"
on public.documents for update
using (owner_id = auth.uid())
with check (owner_id = auth.uid());

drop policy if exists "own documents delete" on public.documents;
create policy "own documents delete"
on public.documents for delete
using (owner_id = auth.uid());

drop policy if exists "own notifications read" on public.notifications;
create policy "own notifications read"
on public.notifications for select
using (user_id = auth.uid() or public.is_super_admin());

drop policy if exists "own notifications update" on public.notifications;
create policy "own notifications update"
on public.notifications for update
using (user_id = auth.uid())
with check (user_id = auth.uid());

drop policy if exists "admin notifications create" on public.notifications;
create policy "admin notifications create"
on public.notifications for insert
with check (public.is_super_admin());

drop policy if exists "audit read scoped" on public.audit_events;
create policy "audit read scoped"
on public.audit_events for select
using (actor_id = auth.uid() or public.is_super_admin());

drop policy if exists "own support requests read" on public.support_requests;
create policy "own support requests read"
on public.support_requests for select
using (user_id = auth.uid() or public.is_super_admin());

drop policy if exists "own support requests create" on public.support_requests;
create policy "own support requests create"
on public.support_requests for insert
with check (
  user_id = auth.uid()
  and status = 'open'
  and admin_note is null
);

drop policy if exists "admin support requests update" on public.support_requests;
create policy "admin support requests update"
on public.support_requests for update
using (public.is_super_admin())
with check (public.is_super_admin());

drop policy if exists "private document upload" on storage.objects;
create policy "private document upload"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'mizan-private'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "private document read" on storage.objects;
create policy "private document read"
on storage.objects for select to authenticated
using (
  bucket_id = 'mizan-private'
  and owner_id = auth.uid()::text
);

drop policy if exists "private document delete" on storage.objects;
create policy "private document delete"
on storage.objects for delete to authenticated
using (
  bucket_id = 'mizan-private'
  and owner_id = auth.uid()::text
);

drop trigger if exists role_assignments_set_updated_at
  on public.role_assignments;
create trigger role_assignments_set_updated_at
before update on public.role_assignments
for each row execute function public.set_updated_at();

drop trigger if exists role_assignments_protect_primary_role
  on public.role_assignments;
create trigger role_assignments_protect_primary_role
before update of primary_role on public.role_assignments
for each row execute function public.protect_permanent_role_assignment();

drop trigger if exists verification_applications_set_updated_at
  on public.verification_applications;
create trigger verification_applications_set_updated_at
before update on public.verification_applications
for each row execute function public.set_updated_at();

drop trigger if exists organisations_set_updated_at
  on public.organisations;
create trigger organisations_set_updated_at
before update on public.organisations
for each row execute function public.set_updated_at();

drop trigger if exists review_assignments_set_updated_at
  on public.review_assignments;
create trigger review_assignments_set_updated_at
before update on public.review_assignments
for each row execute function public.set_updated_at();

drop trigger if exists question_assignments_set_updated_at
  on public.question_assignments;
create trigger question_assignments_set_updated_at
before update on public.question_assignments
for each row execute function public.set_updated_at();

drop trigger if exists beneficiary_applications_set_updated_at
  on public.beneficiary_applications;
create trigger beneficiary_applications_set_updated_at
before update on public.beneficiary_applications
for each row execute function public.set_updated_at();

drop trigger if exists beneficiary_assignments_set_updated_at
  on public.beneficiary_assignments;
create trigger beneficiary_assignments_set_updated_at
before update on public.beneficiary_assignments
for each row execute function public.set_updated_at();

drop trigger if exists documents_set_updated_at on public.documents;
create trigger documents_set_updated_at
before update on public.documents
for each row execute function public.set_updated_at();

drop trigger if exists support_requests_set_updated_at
  on public.support_requests;
create trigger support_requests_set_updated_at
before update on public.support_requests
for each row execute function public.set_updated_at();

drop trigger if exists verification_application_notify
  on public.verification_applications;
create trigger verification_application_notify
after update on public.verification_applications
for each row execute function public.notify_verification_decision();

drop trigger if exists review_assignment_notify
  on public.review_assignments;
create trigger review_assignment_notify
after insert on public.review_assignments
for each row execute function public.notify_new_assignment();

drop trigger if exists question_assignment_notify
  on public.question_assignments;
create trigger question_assignment_notify
after insert on public.question_assignments
for each row execute function public.notify_new_assignment();

drop trigger if exists beneficiary_assignment_notify
  on public.beneficiary_assignments;
create trigger beneficiary_assignment_notify
after insert on public.beneficiary_assignments
for each row execute function public.notify_new_assignment();

drop trigger if exists appointment_case_consent on public.appointments;
create trigger appointment_case_consent
after insert on public.appointments
for each row execute function public.grant_appointment_case_access();

-- Super Admin bootstrap (use a dedicated account that has no other role):
-- insert into public.platform_admins(user_id)
-- select id from auth.users where email = 'YOUR_ADMIN_EMAIL'
-- on conflict (user_id) do update set active = true;
-- Run this migration again to mirror that manual grant into role_assignments.
