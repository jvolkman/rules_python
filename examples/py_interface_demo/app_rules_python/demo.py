"""Demo binary exercising fake_protobuf under rules_python."""

import greeter
import pb_runtime

print(greeter.greet("world"))
print("pb_runtime.__file__:", pb_runtime.__file__)
print("pb_runtime.__cached__:", pb_runtime.__cached__)
