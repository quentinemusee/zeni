-- V1.1, contributions: the kinds the next migration needs. A value added to
-- an enum cannot be used before the end of the transaction that adds it.

alter type public.space_request_kind add value 'contribution_plan';
alter type public.notification_kind add value 'contribution_missing';
