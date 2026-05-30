defmodule SesameDvr.Failover.Feature do
  @moduledoc false

  alias SesameDvr.LicenseGuard

  @name "dvr_failover"

  def name, do: @name

  def require_enabled do
    LicenseGuard.require_feature(@name)
  end

  def enabled? do
    require_enabled() == :ok
  end
end
