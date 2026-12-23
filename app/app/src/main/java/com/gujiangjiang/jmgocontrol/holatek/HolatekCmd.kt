package com.gujiangjiang.jmgocontrol.holatek

/** HolatekOSConfig.Command —— 已实测确认的命令码（详表见 docs/settings-api.md） */
object HolatekCmd {
    const val SVC_DLP = 0
    const val SVC_TV = 1
    const val SVC_UPDATE = 2

    const val LUMINANCE = 100
    const val CONTRAST = 101
    const val VIDEO_MODE = 102
    const val ASPECT_RATIO = 103
    const val DIGITAL_ZOOM = 104
    const val TRAPEZOID_AUTO = 105
    const val TRAPEZOID_HAND = 106
    const val PROJECTION_MODEL = 108
    const val COLOR_RGB = 109
    const val COLOR_G = 110
    const val COLOR_B = 111
    const val FAN_SPEED = 112
    const val AC_DC_STATE = 115
    const val BATTERY = 116
    const val POWER_ON_DLP = 120
    const val POWER_CTRL_DLP = 121
    const val SHUTDOWN = 122
    const val RESTORE_DEFAULT = 124
    const val VERSION_DLP = 126
    const val VERSION_MCU = 127
    const val TIMER_SHUTDOWN = 129
    const val LOW_POWER_MODE = 132
    const val VIDEO_MODEL = 140
    const val DISPLAY_ZOOM_IN = 142
    const val SN = 147
    const val FOCUS_AUTO_ON_BOOT = 150
    const val CALIBRATION = 160
    const val FACTORY_MODE = 162

    const val TV_3D_MODE = 400
    const val TV_3D_TO_2D = 401
    const val TV_INPUTSOURCE = 403
    const val TV_SOUND_MODE = 404
    const val TV_SPDIF = 408
    const val TV_SOUND_OUTPUT = 421
    const val TV_MUTE_ON = 422
    const val TV_MUTE_OFF = 423
    const val TV_INPUTSOURCE_BOOT = 424
    const val TV_BT_MODE = 427

    const val ACTION_AUTO_ADJUST = "android.intent.action.auto_adjust"
    const val ACTION_DLP_POWER_ON = "android.intent.action.HOLATEK_DLP_POWER_ON"
    const val ACTION_ONE_KEY_3D = "android.intent.action.HOLATEK_ONE_KEY_THREED"
}
