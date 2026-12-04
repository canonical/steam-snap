#!/bin/bash

dir=$(dirname "$0")
status=0

("$dir/glx" && echo "GLX passed") || {
  echo "GLX failed"
  status=1
}
("$dir/vulkan" && echo "Vulkan passed") || {
  echo "Vulkan failed"
  status=1
}

exit "$status"
