-- =====================================================
-- Authoritative Order / Owner Confirmation / Payment /
-- Fulfillment State Machine Schema
-- =====================================================

-- ---------- Utility ----------
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

-- ---------- Enums ----------
DO $$ BEGIN
  CREATE TYPE public.order_status AS ENUM (
    'Pending',
    'Confirmed',
    'In Transit',
    'Picked Up',
    'Delivered',
    'Cancelled',
    'Rejected'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.owner_confirmation_status AS ENUM (
    'pending',
    'confirmed',
    'rejected'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.payment_status AS ENUM (
    'pending',
    'initiated',
    'paid',
    'verified',
    'failed',
    'cancelled',
    'refunded'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.fulfillment_status AS ENUM (
    'pending_owner',
    'confirmed_unpaid',
    'pickup_scheduled',
    'arrived_pickup',
    'loading',
    'picked_up',
    'in_transit',
    'arrived_destination',
    'offloading',
    'delivered',
    'rejected',
    'cancelled'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- ---------- Orders ----------
CREATE TABLE IF NOT EXISTS public.orders (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_number text NOT NULL,
  customer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  truck_id uuid NOT NULL REFERENCES public.trucks(id),
  truck_owner_id uuid NOT NULL,

  pickup_location text NOT NULL,
  pickup_description text,
  pickup_latitude double precision,
  pickup_longitude double precision,

  destination_location text NOT NULL,
  destination_description text,
  destination_latitude double precision,
  destination_longitude double precision,

  distance_km double precision NOT NULL,
  package_type text NOT NULL,
  weight_tons double precision DEFAULT 0,

  total_amount numeric NOT NULL,
  price_breakdown jsonb,

  status public.order_status NOT NULL DEFAULT 'Pending',
  payment_status public.payment_status NOT NULL DEFAULT 'pending',
  fulfillment_status public.fulfillment_status NOT NULL DEFAULT 'pending_owner',
  owner_confirmation_status public.owner_confirmation_status NOT NULL DEFAULT 'pending',
  truck_released boolean DEFAULT false,

  owner_confirmed_at timestamptz,
  owner_rejected_at timestamptz,
  paid_at timestamptz,
  pickup_window_start timestamptz,
  pickup_window_end timestamptz,
  picked_up_at timestamptz,
  delivered_at timestamptz,
  cancel_reason text,
  reject_reason text,

  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),

  CONSTRAINT orders_pkey PRIMARY KEY (id),
  CONSTRAINT orders_amount_positive CHECK (total_amount > 0),

  -- Rule 1: owner gate
  CONSTRAINT chk_orders_owner_gate CHECK (
    owner_confirmation_status = 'confirmed'
    OR fulfillment_status = 'pending_owner'
    OR fulfillment_status = 'rejected'
    OR fulfillment_status = 'cancelled'
  ),

  -- Rule 2: payment gate
  CONSTRAINT chk_orders_payment_gate CHECK (
    payment_status IN ('paid', 'verified')
    OR fulfillment_status IN ('pending_owner', 'confirmed_unpaid', 'rejected', 'cancelled')
  )
);

CREATE INDEX IF NOT EXISTS orders_customer_idx ON public.orders(customer_id);
CREATE INDEX IF NOT EXISTS orders_truck_idx ON public.orders(truck_id);
CREATE INDEX IF NOT EXISTS orders_owner_idx ON public.orders(truck_owner_id);
CREATE INDEX IF NOT EXISTS orders_status_idx ON public.orders(status);
CREATE INDEX IF NOT EXISTS orders_created_at_idx ON public.orders(created_at);
CREATE INDEX IF NOT EXISTS orders_payment_status_idx ON public.orders(payment_status);
CREATE INDEX IF NOT EXISTS orders_fulfillment_status_idx ON public.orders(fulfillment_status);
CREATE INDEX IF NOT EXISTS orders_owner_confirmation_idx ON public.orders(owner_confirmation_status);

DROP TRIGGER IF EXISTS set_orders_updated_at ON public.orders;
CREATE TRIGGER set_orders_updated_at
BEFORE UPDATE ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- ---------- Status History ----------
CREATE TABLE IF NOT EXISTS public.order_status_history (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  from_fulfillment public.fulfillment_status,
  to_fulfillment public.fulfillment_status NOT NULL,
  from_payment public.payment_status,
  to_payment public.payment_status,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  actor_role text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT order_status_history_pkey PRIMARY KEY (id)
);

CREATE INDEX IF NOT EXISTS order_status_history_order_idx
ON public.order_status_history(order_id, created_at DESC);

-- ---------- Payment Records ----------
CREATE TABLE IF NOT EXISTS public.order_payments (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  payer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  amount numeric NOT NULL,
  currency text NOT NULL DEFAULT 'TZS',
  payment_method text NOT NULL,
  payment_provider text,
  provider_transaction_id text,
  payment_reference text,
  payment_status public.payment_status NOT NULL DEFAULT 'pending',
  paid_at timestamptz,
  verified_at timestamptz,
  notes text,
  remaining_amount numeric,
  order_amount numeric,
  name text,
  phone numeric,
  control_number_type text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT order_payments_pkey PRIMARY KEY (id),
  CONSTRAINT order_payments_amount_positive CHECK (amount > 0)
);

CREATE INDEX IF NOT EXISTS order_payments_order_idx ON public.order_payments(order_id);
CREATE INDEX IF NOT EXISTS order_payments_payer_idx ON public.order_payments(payer_id);
CREATE INDEX IF NOT EXISTS order_payments_created_idx ON public.order_payments(created_at);
CREATE INDEX IF NOT EXISTS order_payments_status_idx ON public.order_payments(payment_status);

DROP TRIGGER IF EXISTS set_order_payments_updated_at ON public.order_payments;
CREATE TRIGGER set_order_payments_updated_at
BEFORE UPDATE ON public.order_payments
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- ---------- Pickup / Delivery Checkpoints ----------
CREATE TABLE IF NOT EXISTS public.order_pickups (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  contact_name text,
  contact_phone text,
  otp_code text,
  otp_verified_at timestamptz,
  arrived_at timestamptz,
  loading_started_at timestamptz,
  loading_finished_at timestamptz,
  picked_up_at timestamptz,
  pickup_photos jsonb,
  pickup_signature_url text,
  pickup_notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT order_pickups_pkey PRIMARY KEY (id)
);

CREATE INDEX IF NOT EXISTS order_pickups_order_idx ON public.order_pickups(order_id);

DROP TRIGGER IF EXISTS set_order_pickups_updated_at ON public.order_pickups;
CREATE TRIGGER set_order_pickups_updated_at
BEFORE UPDATE ON public.order_pickups
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TABLE IF NOT EXISTS public.order_deliveries (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  arrived_at timestamptz,
  offloading_started_at timestamptz,
  offloading_finished_at timestamptz,
  delivered_at timestamptz,
  delivery_photos jsonb,
  delivery_signature_url text,
  receiver_name text,
  receiver_phone text,
  delivery_notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT order_deliveries_pkey PRIMARY KEY (id)
);

CREATE INDEX IF NOT EXISTS order_deliveries_order_idx ON public.order_deliveries(order_id);

DROP TRIGGER IF EXISTS set_order_deliveries_updated_at ON public.order_deliveries;
CREATE TRIGGER set_order_deliveries_updated_at
BEFORE UPDATE ON public.order_deliveries
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- ---------- Transition Validation ----------
CREATE OR REPLACE FUNCTION public.validate_order_state_transition()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  allow_transition boolean;
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;

  -- Owner transitions: pending -> confirmed|rejected only
  IF NEW.owner_confirmation_status <> OLD.owner_confirmation_status THEN
    allow_transition := (
      OLD.owner_confirmation_status = 'pending'
      AND NEW.owner_confirmation_status IN ('confirmed', 'rejected')
    );
    IF NOT allow_transition THEN
      RAISE EXCEPTION 'Invalid owner_confirmation transition: % -> %',
        OLD.owner_confirmation_status, NEW.owner_confirmation_status;
    END IF;
  END IF;

  -- Payment transitions
  IF NEW.payment_status <> OLD.payment_status THEN
    allow_transition := (
      (OLD.payment_status = 'pending' AND NEW.payment_status = 'initiated') OR
      (OLD.payment_status = 'initiated' AND NEW.payment_status IN ('paid', 'failed')) OR
      (OLD.payment_status = 'paid' AND NEW.payment_status IN ('verified', 'refunded'))
    );
    IF NOT allow_transition THEN
      RAISE EXCEPTION 'Invalid payment transition: % -> %', OLD.payment_status, NEW.payment_status;
    END IF;
  END IF;

  -- Fulfillment transitions + cancellation rule after pickup
  IF NEW.fulfillment_status <> OLD.fulfillment_status THEN
    allow_transition := (
      (NEW.fulfillment_status = 'cancelled' AND OLD.fulfillment_status IN (
        'pending_owner','confirmed_unpaid','pickup_scheduled','arrived_pickup','loading','rejected'
      )) OR
      (OLD.fulfillment_status = 'pending_owner' AND NEW.fulfillment_status = 'confirmed_unpaid') OR
      (OLD.fulfillment_status = 'confirmed_unpaid' AND NEW.fulfillment_status = 'pickup_scheduled') OR
      (OLD.fulfillment_status = 'pickup_scheduled' AND NEW.fulfillment_status = 'arrived_pickup') OR
      (OLD.fulfillment_status = 'arrived_pickup' AND NEW.fulfillment_status = 'loading') OR
      (OLD.fulfillment_status = 'loading' AND NEW.fulfillment_status = 'picked_up') OR
      (OLD.fulfillment_status = 'picked_up' AND NEW.fulfillment_status = 'in_transit') OR
      (OLD.fulfillment_status = 'in_transit' AND NEW.fulfillment_status = 'arrived_destination') OR
      (OLD.fulfillment_status = 'arrived_destination' AND NEW.fulfillment_status = 'offloading') OR
      (OLD.fulfillment_status = 'offloading' AND NEW.fulfillment_status = 'delivered')
    );

    IF NOT allow_transition THEN
      RAISE EXCEPTION 'Invalid fulfillment transition: % -> %', OLD.fulfillment_status, NEW.fulfillment_status;
    END IF;
  END IF;

  -- Rule 1: owner gate
  IF NEW.owner_confirmation_status <> 'confirmed'
     AND NEW.fulfillment_status NOT IN ('pending_owner', 'rejected', 'cancelled') THEN
    RAISE EXCEPTION 'Owner gate violated: owner not confirmed';
  END IF;

  -- Rule 2: payment gate
  IF NEW.payment_status NOT IN ('paid', 'verified')
     AND NEW.fulfillment_status NOT IN ('pending_owner', 'confirmed_unpaid', 'rejected', 'cancelled') THEN
    RAISE EXCEPTION 'Payment gate violated: payment must be paid/verified';
  END IF;

  -- Rule 4: cancellation forbidden after pickup
  IF OLD.fulfillment_status IN ('picked_up', 'in_transit', 'arrived_destination', 'offloading', 'delivered')
     AND NEW.fulfillment_status = 'cancelled' THEN
    RAISE EXCEPTION 'Cancellation not allowed after pickup (responsibility transferred)';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_order_state_transition ON public.orders;
CREATE TRIGGER trg_validate_order_state_transition
BEFORE UPDATE ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.validate_order_state_transition();

-- ---------- Sync order.payment_status from order_payments ----------
CREATE OR REPLACE FUNCTION public.sync_order_payment_status()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  UPDATE public.orders
  SET payment_status = NEW.payment_status,
      paid_at = CASE
        WHEN NEW.payment_status IN ('paid', 'verified') THEN coalesce(NEW.paid_at, now())
        ELSE paid_at
      END
  WHERE id = NEW.order_id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_order_payment_status ON public.order_payments;
CREATE TRIGGER trg_sync_order_payment_status
AFTER INSERT OR UPDATE OF payment_status, paid_at, verified_at
ON public.order_payments
FOR EACH ROW
EXECUTE FUNCTION public.sync_order_payment_status();

-- ---------- History Logging ----------
CREATE OR REPLACE FUNCTION public.log_order_status_transition()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.fulfillment_status IS DISTINCT FROM OLD.fulfillment_status
     OR NEW.payment_status IS DISTINCT FROM OLD.payment_status THEN
    INSERT INTO public.order_status_history (
      order_id,
      from_fulfillment,
      to_fulfillment,
      from_payment,
      to_payment,
      actor_id,
      actor_role,
      note
    ) VALUES (
      NEW.id,
      OLD.fulfillment_status,
      NEW.fulfillment_status,
      OLD.payment_status,
      NEW.payment_status,
      auth.uid(),
      'system',
      'Auto logged transition'
    );
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_order_status_transition ON public.orders;
CREATE TRIGGER trg_log_order_status_transition
AFTER UPDATE ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.log_order_status_transition();

-- ---------- RLS ----------
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Customers can view own orders" ON public.orders;
CREATE POLICY "Customers can view own orders"
ON public.orders
FOR SELECT
USING (auth.uid() = customer_id);

DROP POLICY IF EXISTS "Customers can insert own orders" ON public.orders;
CREATE POLICY "Customers can insert own orders"
ON public.orders
FOR INSERT
WITH CHECK (auth.uid() = customer_id);

DROP POLICY IF EXISTS "Truck owners can view assigned orders" ON public.orders;
CREATE POLICY "Truck owners can view assigned orders"
ON public.orders
FOR SELECT
USING (auth.uid() = truck_owner_id);

DROP POLICY IF EXISTS "Truck owners can update assigned orders" ON public.orders;
CREATE POLICY "Truck owners can update assigned orders"
ON public.orders
FOR UPDATE
USING (auth.uid() = truck_owner_id);
