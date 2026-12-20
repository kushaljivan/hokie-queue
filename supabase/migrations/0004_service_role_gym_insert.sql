-- 0001/0002 stripped default grants; the fetch-gyms function (service_role) must write readings.
grant insert on public.gym_readings to service_role;
grant usage on sequence public.gym_readings_id_seq to service_role;
