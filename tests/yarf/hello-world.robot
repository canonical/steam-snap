*** Settings ***
Documentation    Check that YARF can send input and read the Ubuntu desktop over VNC.
Resource         kvm.resource

*** Test Cases ***
Display Hello World Over VNC
    Wait Until Keyword Succeeds    3 min    2 sec    Open GNOME Run Dialog
    Type String    zenity --info --title='YARF smoke test' --text='Hello world' --width=400
    Keys Combo    Return
    Match Text    regex:(?m)^Hello world$    timeout=30
    Keys Combo    Return

*** Keywords ***
Open GNOME Run Dialog
    [Documentation]    Wait for the desktop before sending keys to avoid interrupting boot or login.
    ${matches}    ${screen}=    Match Text    regex:(?m)^Home$    timeout=0
    ${center}=    Evaluate    ($screen.width // 4, $screen.height // 4, $screen.width * 3 // 4, $screen.height * 3 // 4)
    Keys Combo    Alt_L    F2
    Match Text    Run a Command    timeout=3    region=${center}
