`timescale 1ns / 1ps
//==============================================================================
//  Zegar z alarmem - Nexys4 DDR (Artix-7, zegar 100 MHz)
//
//  WYSWIETLACZ (8 cyfr, AN7 = skrajnie lewa cyfra):
//    disp 1 = AN7..AN4 : aktualna godzina  GG.MM  (kropka miga co 1 s)
//    disp 2 = AN3..AN0 : godzina alarmu    GG.MM
//    (parametr SWAP_DISP = 1 zamienia polowki wyswietlacza miejscami)
//
//  USTAWIANIE AKTUALNEJ GODZINY - przyciski
//  (przytrzymanie > 0,5 s = autopowtarzanie, 8 krokow na sekunde):
//    BTNU : godziny +1            BTND : godziny -1
//    BTNR : minuty  +1            BTNL : minuty  -1
//    - zmiana minut zeruje sekundy (latwo zsynchronizowac zegar co do sekundy)
//    - godziny i minuty przewijaja sie niezaleznie (59 -> 00 nie zmienia godziny)
//
//  USTAWIANIE ALARMU - switche SW[15:0], kod BCD (4 switche = 1 cyfra):
//    SW[15:12] dziesiatki godzin (0..2)    SW[11:8] jednostki godzin (0..9)
//    SW[7:4]   dziesiatki minut  (0..5)    SW[3:0]  jednostki minut  (0..9)
//    Wartosc spoza zakresu jest obcinana do maksimum (np. 3x -> 2x, 27 -> 23),
//    wiec na disp 2 zawsze widac godzine alarmu, ktora naprawde obowiazuje.
//
//  ALARM:
//    LED[0] zapala sie w chwili, gdy aktualna godzina zrowna sie z godzina
//    alarmu (GG:MM), i swieci az do nacisniecia BTNC. Po skasowaniu nie
//    zapala sie ponownie w tej samej minucie.
//==============================================================================
module top #(
    parameter integer CLK_HZ    = 100_000_000,  // czestotliwosc zegara [Hz]
    parameter integer SWAP_DISP = 0             // 1 = zamiana disp 1 <-> disp 2
)(
    input  wire        CLK100MHZ,
    input  wire [15:0] SW,
    input  wire        BTNC,
    input  wire        BTNU,
    input  wire        BTND,
    input  wire        BTNL,
    input  wire        BTNR,
    output wire [15:0] LED,
    output wire        CA, CB, CC, CD, CE, CF, CG,
    output wire        DP,
    output wire [7:0]  AN
);

    wire clk = CLK100MHZ;

    // czasy przeliczone na takty zegara
    localparam integer DEBOUNCE_CYC = CLK_HZ / 50;    // 20 ms  - drgania stykow
    localparam integer REP_DELAY    = CLK_HZ / 2;     // 0,5 s  - start autopowtarzania
    localparam integer REP_RATE     = CLK_HZ / 8;     // 125 ms - okres autopowtarzania
    localparam integer SCAN_CYC     = CLK_HZ / 1000;  // 1 ms   - czas swiecenia 1 cyfry

    //==========================================================================
    // 1. Przyciski -> impulsy trwajace 1 takt zegara
    //==========================================================================
    wire hour_up, hour_dn, min_up, min_dn, alarm_clr;

    debounce_btn #(.DEBOUNCE_CYC(DEBOUNCE_CYC), .AUTOREPEAT(1),
                   .DELAY_CYC(REP_DELAY), .RATE_CYC(REP_RATE))
        u_btnu (.clk(clk), .btn(BTNU), .pulse(hour_up));

    debounce_btn #(.DEBOUNCE_CYC(DEBOUNCE_CYC), .AUTOREPEAT(1),
                   .DELAY_CYC(REP_DELAY), .RATE_CYC(REP_RATE))
        u_btnd (.clk(clk), .btn(BTND), .pulse(hour_dn));

    debounce_btn #(.DEBOUNCE_CYC(DEBOUNCE_CYC), .AUTOREPEAT(1),
                   .DELAY_CYC(REP_DELAY), .RATE_CYC(REP_RATE))
        u_btnr (.clk(clk), .btn(BTNR), .pulse(min_up));

    debounce_btn #(.DEBOUNCE_CYC(DEBOUNCE_CYC), .AUTOREPEAT(1),
                   .DELAY_CYC(REP_DELAY), .RATE_CYC(REP_RATE))
        u_btnl (.clk(clk), .btn(BTNL), .pulse(min_dn));

    debounce_btn #(.DEBOUNCE_CYC(DEBOUNCE_CYC), .AUTOREPEAT(0),
                   .DELAY_CYC(REP_DELAY), .RATE_CYC(REP_RATE))
        u_btnc (.clk(clk), .btn(BTNC), .pulse(alarm_clr));

    //==========================================================================
    // 2. Zegar: sekundy / minuty / godziny (liczone binarnie)
    //==========================================================================
    localparam integer PW = $clog2(CLK_HZ);
    localparam [PW-1:0] PRESC_MAX  = CLK_HZ - 1;
    localparam [PW-1:0] PRESC_HALF = CLK_HZ / 2;

    reg [PW-1:0] presc   = 0;       // dzielnik 100 MHz -> 1 Hz
    reg [5:0]    seconds = 6'd0;    // 0..59
    reg [5:0]    minutes = 6'd0;    // 0..59
    reg [4:0]    hours   = 5'd0;    // 0..23

    wire tick    = (presc == PRESC_MAX);                  // 1 impuls na sekunde
    wire set_min = min_up | min_dn;                       // reczna zmiana minut
    wire sec_ovf = tick & (seconds == 6'd59) & ~set_min;  // koniec minuty
    wire min_ovf = sec_ovf & (minutes == 6'd59);          // koniec godziny

    always @(posedge clk) begin
        // dzielnik - zerowany takze przy recznej zmianie minut
        if (tick || set_min) presc <= 0;
        else                 presc <= presc + 1'b1;

        // sekundy
        if (set_min)   seconds <= 6'd0;
        else if (tick) seconds <= (seconds == 6'd59) ? 6'd0 : seconds + 6'd1;

        // minuty (przyciski maja pierwszenstwo przed biegiem zegara)
        if (min_up || sec_ovf) minutes <= (minutes == 6'd59) ? 6'd0  : minutes + 6'd1;
        else if (min_dn)       minutes <= (minutes == 6'd0)  ? 6'd59 : minutes - 6'd1;

        // godziny
        if (hour_up || min_ovf) hours <= (hours == 5'd23) ? 5'd0  : hours + 5'd1;
        else if (hour_dn)       hours <= (hours == 5'd0)  ? 5'd23 : hours - 5'd1;
    end

    // aktualna godzina rozbita na cyfry dziesietne
    // (dzielenie przez stala jest syntezowalne - dla 0..59 to kilka LUT-ow)
    wire [3:0] cur_h10 = hours   / 10;
    wire [3:0] cur_h1  = hours   % 10;
    wire [3:0] cur_m10 = minutes / 10;
    wire [3:0] cur_m1  = minutes % 10;

    //==========================================================================
    // 3. Godzina alarmu ze switchy (BCD), obcieta do zakresu 00:00..23:59
    //==========================================================================
    (* ASYNC_REG = "TRUE" *) reg [15:0] sw_meta = 16'd0, sw_sync = 16'd0;
    always @(posedge clk) begin         // synchronizacja switchy z zegarem
        sw_meta <= SW;
        sw_sync <= sw_meta;
    end

    wire [3:0] sw_h10 = sw_sync[15:12];
    wire [3:0] sw_h1  = sw_sync[11:8];
    wire [3:0] sw_m10 = sw_sync[7:4];
    wire [3:0] sw_m1  = sw_sync[3:0];

    wire [3:0] al_h10 = (sw_h10 > 4'd2) ? 4'd2 : sw_h10;
    wire [3:0] al_h1  = (al_h10 == 4'd2 && sw_h1 > 4'd3) ? 4'd3 :   // max 23
                        (sw_h1 > 4'd9)                   ? 4'd9 : sw_h1;
    wire [3:0] al_m10 = (sw_m10 > 4'd5) ? 4'd5 : sw_m10;
    wire [3:0] al_m1  = (sw_m1  > 4'd9) ? 4'd9 : sw_m1;

    //==========================================================================
    // 4. Alarm: LED0 zapala sie w chwili zrownania sie godzin, gasi ja BTNC
    //==========================================================================
    wire match = (cur_h10 == al_h10) && (cur_h1 == al_h1) &&
                 (cur_m10 == al_m10) && (cur_m1 == al_m1);

    reg match_d   = 1'b1;   // 1 na starcie: brak falszywego alarmu po wgraniu bitstreamu
    reg alarm_led = 1'b0;
    always @(posedge clk) begin
        match_d <= match;
        if (alarm_clr)              alarm_led <= 1'b0;  // BTNC gasi diode
        else if (match && !match_d) alarm_led <= 1'b1;  // moment zrownania sie godzin
    end

    assign LED = {15'd0, alarm_led};

    //==========================================================================
    // 5. Wyswietlacz: multipleksowanie 8 cyfr (kazda swieci 1 ms -> 125 Hz)
    //==========================================================================
    localparam integer SW_ = $clog2(SCAN_CYC);
    localparam [SW_-1:0] SCAN_MAX = SCAN_CYC - 1;

    reg [SW_-1:0] scan_cnt = 0;
    reg [2:0] digit = 3'd0;             // aktualnie zapalona cyfra (0 = AN0)
    always @(posedge clk) begin
        if (scan_cnt == SCAN_MAX) begin
            scan_cnt <= 0;
            digit    <= digit + 3'd1;
        end else
            scan_cnt <= scan_cnt + 1'b1;
    end

    // pozycja logiczna: 7..4 = disp 1 (aktualna), 3..0 = disp 2 (alarm)
    wire [2:0] pos   = (SWAP_DISP != 0) ? (digit ^ 3'b100) : digit;
    wire       blink = (presc < PRESC_HALF);   // kropka swieci przez pol sekundy

    reg [3:0] value;
    reg       dp_on;
    always @(*) begin
        dp_on = 1'b0;
        case (pos)
            3'd7:    value = cur_h10;
            3'd6:    begin value = cur_h1; dp_on = blink; end   // GG.MM (miga)
            3'd5:    value = cur_m10;
            3'd4:    value = cur_m1;
            3'd3:    value = al_h10;
            3'd2:    begin value = al_h1;  dp_on = 1'b1;  end   // GG.MM
            3'd1:    value = al_m10;
            default: value = al_m1;
        endcase
    end

    // dekoder 7-segmentowy: bity {g,f,e,d,c,b,a}, aktywne zerem
    function [6:0] seg7;
        input [3:0] d;
        begin
            case (d)
                4'd0:    seg7 = 7'b1000000;
                4'd1:    seg7 = 7'b1111001;
                4'd2:    seg7 = 7'b0100100;
                4'd3:    seg7 = 7'b0110000;
                4'd4:    seg7 = 7'b0011001;
                4'd5:    seg7 = 7'b0010010;
                4'd6:    seg7 = 7'b0000010;
                4'd7:    seg7 = 7'b1111000;
                4'd8:    seg7 = 7'b0000000;
                4'd9:    seg7 = 7'b0010000;
                default: seg7 = 7'b0111111;   // '-'
            endcase
        end
    endfunction

    // wyjscia rejestrowane (bez szpilek); anody, segmenty i kropka aktywne zerem
    reg [7:0] an_r  = 8'hFF;
    reg [6:0] seg_r = 7'h7F;
    reg       dp_r  = 1'b1;
    always @(posedge clk) begin
        an_r  <= ~(8'd1 << digit);
        seg_r <= seg7(value);
        dp_r  <= ~dp_on;
    end

    assign AN = an_r;
    assign {CG, CF, CE, CD, CC, CB, CA} = seg_r;
    assign DP = dp_r;

endmodule


//==============================================================================
//  Przycisk: synchronizacja + eliminacja drgan stykow + impuls 1-taktowy
//  przy nacisnieciu (+ opcjonalne autopowtarzanie przy przytrzymaniu)
//==============================================================================
module debounce_btn #(
    parameter integer DEBOUNCE_CYC = 2_000_000,   // 20 ms przy 100 MHz
    parameter integer AUTOREPEAT   = 0,           // 1 = autopowtarzanie
    parameter integer DELAY_CYC    = 50_000_000,  // po jakim czasie start powtarzania
    parameter integer RATE_CYC     = 12_500_000   // okres powtarzania (<= DELAY_CYC)
)(
    input  wire clk,
    input  wire btn,          // surowy sygnal z przycisku (1 = wcisniety)
    output reg  pulse = 1'b0  // 1 takt przy nacisnieciu i przy kazdym powtorzeniu
);
    // synchronizacja (2 przerzutniki) - ochrona przed metastabilnoscia
    (* ASYNC_REG = "TRUE" *) reg btn_meta = 1'b0, btn_sync = 1'b0;
    always @(posedge clk) begin
        btn_meta <= btn;
        btn_sync <= btn_meta;
    end

    // eliminacja drgan: nowy stan przyjmowany dopiero, gdy wejscie
    // jest stabilne przez DEBOUNCE_CYC kolejnych taktow
    localparam integer DW = $clog2(DEBOUNCE_CYC);
    localparam [DW-1:0] DB_MAX = DEBOUNCE_CYC - 1;

    reg          state  = 1'b0;     // stan przycisku po odfiltrowaniu drgan
    reg [DW-1:0] db_cnt = 0;
    always @(posedge clk) begin
        if (btn_sync == state)
            db_cnt <= 0;
        else if (db_cnt == DB_MAX) begin
            state  <= btn_sync;
            db_cnt <= 0;
        end else
            db_cnt <= db_cnt + 1'b1;
    end

    // impuls przy nacisnieciu + autopowtarzanie
    localparam integer HW = $clog2(DELAY_CYC);
    localparam [HW-1:0] HOLD_MAX  = DELAY_CYC - 1;
    localparam [HW-1:0] HOLD_NEXT = DELAY_CYC - RATE_CYC;

    reg          state_d  = 1'b0;
    reg [HW-1:0] hold_cnt = 0;
    always @(posedge clk) begin
        state_d <= state;
        pulse   <= 1'b0;
        if (state && !state_d) begin                 // wlasnie wcisniety
            pulse    <= 1'b1;
            hold_cnt <= 0;
        end else if (state && AUTOREPEAT != 0) begin // trzymany
            if (hold_cnt == HOLD_MAX) begin
                pulse    <= 1'b1;
                hold_cnt <= HOLD_NEXT;               // kolejny impuls za RATE_CYC taktow
            end else
                hold_cnt <= hold_cnt + 1'b1;
        end
    end
endmodule