*** Settings ***
Resource    kvm.resource

*** Test Cases ***
Wait For The Logged-In Desktop
    Wait Until Keyword Succeeds    3 min    2 sec    Match Text    regex:(?m)^Home$    timeout=0
