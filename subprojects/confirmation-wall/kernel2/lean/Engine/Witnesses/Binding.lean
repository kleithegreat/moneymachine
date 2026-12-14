import Engine.Witnesses.Inputs
import Engine.StartProofs

namespace Engine.Laws

open Engine.Machine in
set_option maxHeartbeats 4000000 in
theorem start_traded_ok : isOk (start step4Traded step4Header) = true := by
  decide +kernel

open Engine.Machine in
set_option maxHeartbeats 4000000 in
theorem start_traded_refused :
    isError "E_UNKNOWN_INPUT" (start step4Traded step4HeaderNoTrades) = true := by
  decide +kernel

open Engine.Machine in
set_option maxHeartbeats 4000000 in
theorem start_vol_refused :
    isError "E_UNKNOWN_INPUT" (start step4Vol step4HeaderNoVol) = true := by
  decide +kernel

end Engine.Laws
