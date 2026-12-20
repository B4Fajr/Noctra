import Foundation
import IOKit.pwr_mgt

@MainActor final class TimerDisplay {
    private var id:IOPMAssertionID=0
    var held:Bool {id != 0}
    func update(active:Bool){
        // LidLights dims the panel. Remote clients still need an awake display.
        guard active != held else{return}
        if active {
            var newID:IOPMAssertionID=0
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),"Noctra timer display" as CFString,&newID)==kIOReturnSuccess {
                id=newID
            }
        } else {
            IOPMAssertionRelease(id)
            id=0
        }
    }
}
