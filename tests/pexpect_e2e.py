import pexpect
import time
import sys
import re

print("Starting demo.sh...")
child = pexpect.spawn("./demo.sh", encoding='utf-8', dimensions=(24, 80))

try:
    # Wait for nvim to start
    time.sleep(2)
    
    # Type the command
    child.send(":")
    time.sleep(0.5)
    child.send("AI? What's the capital of France?\r")
    
    # Wait for response
    print("Waiting for response...")
    time.sleep(5)
    
    # Capture screen
    # In nvim, we can run a command to dump the screen, but easiest is to just capture what pexpect saw
    output = child.before
    if child.after:
        output += child.after
        
    print("--- SCREEN OUTPUT ---")
    
    # Clean up escape sequences a bit for readability
    clean_output = re.sub(r'\x1b\[[0-9;]*[a-zA-Z]', '', output)
    print(clean_output)
    print("---------------------")

    # Send quit command
    child.send(":")
    time.sleep(0.5)
    child.send("qa!\r")
    time.sleep(1)

except Exception as e:
    print("Exception:", e)
finally:
    child.terminate(force=True)
