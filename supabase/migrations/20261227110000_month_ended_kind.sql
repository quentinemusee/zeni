-- V1.1, monthly summary: the kind the next migration needs. A value added to
-- an enum cannot be used before the end of the transaction that adds it.

alter type public.notification_kind add value 'month_ended';
