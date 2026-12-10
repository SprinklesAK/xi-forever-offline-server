add_subdirectory(pathfind)

target_sources(xi_map_battle PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/action_queue.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/action_queue.h
    ${CMAKE_CURRENT_SOURCE_DIR}/event_handler.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/event_handler.h
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_container.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_container.h
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_cast_policy.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_cast_policy.h
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_stepin.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_stepin.h
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_host.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_host.h
    ${CMAKE_CURRENT_SOURCE_DIR}/gambits_reach.h
    ${CMAKE_CURRENT_SOURCE_DIR}/pathfind.h
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_engage.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_engage.h
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_spacing.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_spacing.h
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_threat.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/squad_threat.h
    ${CMAKE_CURRENT_SOURCE_DIR}/targetfind.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/targetfind.h
    ${CMAKE_CURRENT_SOURCE_DIR}/trust_enmity_target.h
)
