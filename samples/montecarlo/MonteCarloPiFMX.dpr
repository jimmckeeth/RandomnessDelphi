program MonteCarloPiFMX;

{$Q-}
// Disable overflow checks for intentional 64-bit unsigned PRNG wrap-around
{$R-}
// Disable range checks for high-throughput inner simulation loop

uses
  System.SysUtils,
  System.Types,
  System.UITypes,
  System.Classes,
  System.Variants,
  System.Math,
  System.SyncObjs,
  System.Generics.Collections,
  System.Diagnostics,
  FMX.Types,
  FMX.Text,
  FMX.EditBox,
  FMX.Controls,
  FMX.Forms,
  FMX.Graphics,
  FMX.Dialogs,
  FMX.StdCtrls,
  FMX.Layouts,
  FMX.Objects,
  FMX.Edit,
  FMX.SpinBox,
  FMX.TabControl,
  FMX.Controls.Presentation,
  FMX.ScrollBox;

const
  UI_UPDATE_INTERVAL_MS = 100;
  BATCH_SIZE_PER_THREAD = 50000;
  POINT_LIMIT: Int64 = 0; // 0 = unlimited; otherwise the batch-granularity stopping threshold
  MAX_DELAY_MS = 5000;
  FULL_WIDTH_CHART_MIN_WIDTH = 1050;
  FULL_WIDTH_CHART_MIN_HEIGHT = 900;

  // Modern dark scientific dashboard palette (AARRGGBB)
  COL_BG_DARK      = TAlphaColor($FF0F172A);
  //DeepSlatebackground
  COL_CARD_BG = TAlphaColor($FF1E293B);
  // Elevated card surface
  COL_CARD_BORDER  = TAlphaColor($FF334155);
  //Subtlecardborder
  COL_SUB_BG = TAlphaColor($FF162032);
  // Recessed visualization panel
  COL_TEXT_PRIMARY = TAlphaColor($FFF8FAFC);
  //Crisplighttext
  COL_TEXT_MUTED = TAlphaColor($FF94A3B8);
  // Secondary label text
  COL_ACCENT_IN    = TAlphaColor($FF38BDF8);
  //SkyBlue:Insidecircle
  COL_ACCENT_OUT = TAlphaColor($FFFB7185);
  // Rose Coral: Outside circle
  COL_ACCENT_TRUE  = TAlphaColor($FF34D399);
  //Emerald:TruePi/Startbutton
  COL_ACCENT_CHART = TAlphaColor($FFFBBF24);
  // Amber: Estimated Pi curve
  COL_BTN_STOP     = TAlphaColor($FFE11D48);
  //Crimson:Stopbutton
  COL_BTN_RESET = TAlphaColor($FF475569);
  // Slate: Reset button
  PLOT_BITMAP_SIZE    = 520;
  // Resolution of offscreen dartboard bitmap
  MAX_PENDING_SAMPLES = 4000;
  // Bounded queue size for visual dart samples
  MAX_HISTORY_POINTS  = 240;
  // Maximum data points on convergence chart

type // Represents a single sampled dart coordinate for visual plotting
  TSamplePoint = record
    X: Single;
    Y: Single;
    Inside: Boolean;
  end;
  // Represents a historical estimate snapshot for the convergence chart
  TConvergenceEntry = record
    TotalPoints: Int64;
    EstimatedPi: Double;
  end;
  // Shared thread-safe simulation state accessed by workers and the UI timer
  TSimulationState = class
    private
      FTotalPoints: Int64;
      FInsidePoints: Int64;
      FMaxPoints: Int64;
      FDelayMs: Integer;
      FCaptureVisuals: Integer;
      // 1 = enabled, 0 = disabled (atomic flag)
      FSampleLock: TCriticalSection;
      FPendingSamples: TList<TSamplePoint>;
    public
      constructor Create;
      destructor Destroy; override;
      procedure Reset(AMaxPoints: Int64; ACaptureVisuals: Boolean);
      procedure AddBatchResults(ATotal, AInside: Int64); inline;
      procedure EnqueueSamples(const ASamples: array of TSamplePoint; ACount: Integer);
      procedure DrainSamples(ADest: TList<TSamplePoint>);
      function IsLimitReached: Boolean; inline;
      function GetTotalPoints: Int64; inline;
      function GetInsidePoints: Int64; inline;
      function ShouldCaptureVisuals: Boolean; inline;
      procedure SetCaptureVisuals(AEnabled: Boolean);
      procedure SetDelayMs(AValue: Integer);
      function GetDelayMs: Integer;
  end;
  // Background worker thread executing Monte Carlo random sampling
  TMonteCarloWorker = class(TThread)
    private
      FState: TSimulationState;
      FBatchSize: Integer;
      FSeed: UInt64;
      FRngState: UInt64;
      function NextUInt64: UInt64; inline;
      function NextDouble: Double; inline;
    protected
      procedure Execute; override;
    public
      constructor Create(AState: TSimulationState; ABatchSize: Integer; ASeed: UInt64);
  end;
  // Main FireMonkey application window
  TPiEstimatorForm = class(TForm)
    private // Simulation engine state
      FSimState: TSimulationState;
      FWorkers: TObjectList<TMonteCarloWorker>;
      FUpdateTimer: TTimer;
      FStopwatch: TStopwatch;
      FElapsedBeforePauseSec: Double;
      FIsRunning: Boolean;
      FPlottedDotCount: Integer;
      FMaxVisualDots: Integer;
      // Visualization buffers
      FPlotBitmap: TBitmap;
      FHistory: TList<TConvergenceEntry>;
      FDrainBuffer: TList<TSamplePoint>;

      // Header UI controls
      FStatusBadge: TRectangle;
      FStatusLabel: TLabel;

      // Visualization paint boxes
      FDartboardPaintBox: TPaintBox;
      FChartPaintBox: TPaintBox;
      FPlotCountLabel: TLabel;

      // Telemetry metric labels
      FEstPiLabel: TLabel;
      FTruePiLabel: TLabel;
      FAbsErrorLabel: TLabel;
      FRelErrorLabel: TLabel;
      FTotalPtsLabel: TLabel;
      FInsidePtsLabel: TLabel;
      FSpeedLabel: TLabel;
      FElapsedLabel: TLabel;

      // Configuration controls
      FSpinThreads: TSpinBox;
      FSpinDelay: TSpinBox;
      FSpinVisualCap: TSpinBox;
      FChkEnablePlot: TCheckBox;

      // Action buttons (styled rectangles for crisp cross-platform appearance)
      FBtnStart: TRectangle;
      FBtnStop: TRectangle;
      FBtnReset: TRectangle;

      FRootLayout: TLayout;
      FVisualizationColumn: TLayout;
      FChartCard: TRectangle;

      // UI builder helpers
      procedure BuildUI;
      function CreateCard(AParent: TFmxObject; AAlign: TAlignLayout;
                          AHeight: Single = 0; AWidth: Single = 0): TRectangle;
      function CreateStyledLabel(AParent: TFmxObject; const AText: string;
                                 AFontSize: Single; AColor: TAlphaColor; ABold: Boolean = False;
                                 AAlign: TAlignLayout = TAlignLayout.None): TLabel;
      function CreateMetricTile(AParent: TFmxObject; const ATitle, AInitialVal: string;
                                AValueColor: TAlphaColor; out AValueLabel: TLabel): TRectangle;
      function CreateActionButton(AParent: TFmxObject; const ACaption: string;
                                  AColor: TAlphaColor; AOnClick: TNotifyEvent): TRectangle;
      procedure BuildHeader(AParent: TFmxObject);
      procedure BuildVisualizationPane(AParent: TFmxObject);
      procedure BuildSidebarPane(AParent: TFmxObject);
      procedure BuildConfigTab(AParent: TFmxObject);
      procedure BuildExplanationTab(AParent: TFmxObject);

      // Simulation lifecycle methods
      procedure StartSimulation;
      procedure StopSimulation(ACompleted: Boolean = False);
      procedure ResetSimulation;
      procedure ClearPlotBitmap;
      procedure UpdateButtonStates;
      procedure SetStatus(const AText: string; AColor: TAlphaColor);
      procedure RefreshMetricsAndVisuals;

      // Event handlers
      procedure HandleStartClick(Sender: TObject);
      procedure HandleStopClick(Sender: TObject);
      procedure HandleResetClick(Sender: TObject);
      procedure HandleEnablePlotChange(Sender: TObject);
      procedure HandleDelayChange(Sender: TObject);
      procedure HandleFormResize(Sender: TObject);
      function CommitSpinValue(ASpin: TSpinBox): Boolean;
      procedure HandleButtonMouseEnter(Sender: TObject);
      procedure HandleButtonMouseLeave(Sender: TObject);
      procedure HandleTimerTick(Sender: TObject);
      procedure HandleDartboardPaint(Sender: TObject; Canvas: TCanvas);
      procedure HandleChartPaint(Sender: TObject; Canvas: TCanvas);
    public
      constructor CreateNew(AOwner: TComponent; Dummy: NativeInt = 0); override;
      destructor Destroy; override;
  end;
{===============================================================================
Helper: SplitMix64 for high-quality per-thread PRNG seeding
===============================================================================}
function SplitMix64(var AState: UInt64): UInt64;
begin
  Inc(AState, UInt64($9E3779B97F4A7C15));
  Result := AState;
  Result := (Result xor(Result shr 30))*UInt64($BF58476D1CE4E5B9);
  Result := (Result xor (Result shr 27)) * UInt64($94D049BB133111EB);
  Result := Result xor (Result shr 31);
end;
{===============================================================================
Helper: Format large counts cleanly (e.g., 1,234,567 or 12.45 M/s)
===============================================================================}
function FormatLargeInt(AValue: Int64): string;
begin
  Result := FormatFloat('#,##0', AValue);
end;

function FormatRate(APointsPerSec: Double): string;
begin
  if APointsPerSec >= 1e9 then
    Result := Format('%.2f B/s', [APointsPerSec / 1e9])
  else
    if APointsPerSec >= 1e6 then Result := Format('%.2f M/s', [APointsPerSec / 1e6])
  else
    if APointsPerSec >= 1e3 then Result := Format('%.1f K/s', [APointsPerSec / 1e3])
  else
    Result := Format('%.0f /s', [APointsPerSec]);
end;
{===============================================================================
TSimulationState Implementation
===============================================================================}
constructor TSimulationState.Create;
begin
  inherited Create;
  FSampleLock := TCriticalSection.Create;
  FPendingSamples := TList<TSamplePoint>.Create;
  FCaptureVisuals := 1;
end;

destructor TSimulationState.Destroy;
begin
  FPendingSamples.Free;
  FSampleLock.Free;
  inherited Destroy;
end;

procedure TSimulationState.Reset(AMaxPoints: Int64; ACaptureVisuals: Boolean);
begin
  TInterlocked.Exchange(FTotalPoints, 0);
  TInterlocked.Exchange(FInsidePoints, 0);
  TInterlocked.Exchange(FMaxPoints, AMaxPoints);
  SetCaptureVisuals(ACaptureVisuals);
  FSampleLock.Enter;
  try
    FPendingSamples.Clear;
  finally
    FSampleLock.Leave;
  end;
end;

procedure TSimulationState.AddBatchResults(ATotal, AInside: Int64);
begin
  TInterlocked.Add(FTotalPoints, ATotal);
  TInterlocked.Add(FInsidePoints, AInside);
end;

procedure TSimulationState.EnqueueSamples(const ASamples: array of TSamplePoint; ACount: Integer);

var

  I, SpaceLeft, ToCopy: Integer;
begin
  if ACount <= 0 then Exit;
  // TryEnter avoids stalling compute workers if the UI is briefly draining
  if FSampleLock.TryEnter then
    try
      SpaceLeft := MAX_PENDING_SAMPLES - FPendingSamples.Count;
      if SpaceLeft > 0 then
        begin
          ToCopy := Min(ACount, SpaceLeft);
          for I := 0 to ToCopy - 1 do
            FPendingSamples.Add(ASamples[I]);
        end;
    finally
      FSampleLock.Leave;
    end;
end;

procedure TSimulationState.DrainSamples(ADest: TList<TSamplePoint>);
begin
  ADest.Clear;
  FSampleLock.Enter;
  try
    if FPendingSamples.Count > 0 then
      begin
        ADest.AddRange(FPendingSamples);
        FPendingSamples.Clear;
      end;
  finally
    FSampleLock.Leave;
  end;
end;

function TSimulationState.IsLimitReached: Boolean;

var

  LimitVal: Int64;
begin
  LimitVal := TInterlocked.Read(FMaxPoints);
  Result := (LimitVal > 0) and (TInterlocked.Read(FTotalPoints) >= LimitVal);
end;

function TSimulationState.GetTotalPoints: Int64;
begin
  Result := TInterlocked.Read(FTotalPoints);
end;

function TSimulationState.GetInsidePoints: Int64;
begin
  Result := TInterlocked.Read(FInsidePoints);
end;

function TSimulationState.ShouldCaptureVisuals: Boolean;
begin
  Result := TInterlocked.CompareExchange(FCaptureVisuals, 0, 0) = 1;
end;

procedure TSimulationState.SetCaptureVisuals(AEnabled: Boolean);
begin
  if AEnabled then TInterlocked.Exchange(FCaptureVisuals, 1)
  else TInterlocked.Exchange(FCaptureVisuals, 0);
end;
procedure TSimulationState.SetDelayMs(AValue: Integer);
begin
  TInterlocked.Exchange(FDelayMs, EnsureRange(AValue, 0, MAX_DELAY_MS));
end;

function TSimulationState.GetDelayMs: Integer;
begin
  Result := TInterlocked.CompareExchange(FDelayMs, 0, 0);
end;

{===============================================================================
TMonteCarloWorker Implementation
===============================================================================}
constructor TMonteCarloWorker.Create(AState: TSimulationState; ABatchSize: Integer; ASeed: UInt64);
begin
  inherited Create(True);
  // Create suspended; caller starts all workers together
  FreeOnTerminate := False;
  FState := AState;
  FBatchSize := Max(1000, ABatchSize);
  FSeed := ASeed;
  // Ensure non-zero initial state for XorShift64*
  FRngState := SplitMix64(FSeed);
  if FRngState = 0 then FRngState := UInt64($9E3779B97F4A7C15);
end;

function TMonteCarloWorker.NextUInt64: UInt64;
begin
  // XorShift64* algorithm: fast, statistically strong, completely thread-local
  FRngState := FRngState xor (FRngState shr 12);
  FRngState := FRngState xor (FRngState shl 25);
  FRngState := FRngState xor (FRngState shr 27);
  Result := FRngState * UInt64($2545F4914F6CDD1D);
end;

function TMonteCarloWorker.NextDouble: Double;

const

  INV_2_53 = 1.0 / 9007199254740992.0;
  // 2^-53
begin
  // Convert top 53 random bits into a uniform IEEE-754 double in [0.0, 1.0)
  Result := (NextUInt64 shr 11) * INV_2_53;
end;

procedure TMonteCarloWorker.Execute;

const

  SAMPLES_PER_BATCH = 64;

var

  I: Integer;
  X, Y: Double;
  LocalInside: Int64;
  IsInside: Boolean;
  CaptureVisuals: Boolean;
  SampleBuf: array[0..SAMPLES_PER_BATCH - 1] of TSamplePoint;
  SampleCount: Integer;
  DelayElapsed, DelayRemaining, SleepMs: Integer;
begin
  while not Terminated do
    begin
      if FState.IsLimitReached then Break;
      LocalInside := 0;
      SampleCount := 0;
      CaptureVisuals := FState.ShouldCaptureVisuals;

      // Hot simulation loop: zero locks, zero heap allocations
      for I := 0 to FBatchSize - 1 do
        begin
          X := NextDouble;
          Y := NextDouble;
          IsInside := (X * X + Y * Y) <= 1.0;

          if IsInside then
            Inc(LocalInside);

          // Capture a tiny subset of points per batch for the visual dartboard
          if CaptureVisuals and (SampleCount < SAMPLES_PER_BATCH) then
            begin
              SampleBuf[SampleCount].X := X;
              SampleBuf[SampleCount].Y := Y;
              SampleBuf[SampleCount].Inside := IsInside;
              Inc(SampleCount);
            end;
        end;

      // Atomically publish batch totals to shared state
      FState.AddBatchResults(FBatchSize, LocalInside);

      if SampleCount > 0 then
        FState.EnqueueSamples(SampleBuf, SampleCount);

      // Delay each batch, keeping Stop and live delay changes responsive.
      DelayElapsed := 0;
      while not Terminated do
      begin
        DelayRemaining := FState.GetDelayMs - DelayElapsed;
        if DelayRemaining <= 0 then Break;
        SleepMs := Min(10, DelayRemaining);
        TThread.Sleep(SleepMs);
        Inc(DelayElapsed, SleepMs);
      end;
    end;
end;
{===============================================================================
TPiEstimatorForm Implementation
===============================================================================}
constructor TPiEstimatorForm.CreateNew(AOwner: TComponent; Dummy: NativeInt);
begin
  inherited CreateNew(AOwner, Dummy);
  Caption := 'Monte Carlo Pi Estimator — Delphi 13 FMX';
  Width := 1180;
  Height := 780;
  Position := TFormPosition.ScreenCenter;
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := COL_BG_DARK;
  FSimState := TSimulationState.Create;
  FWorkers := TObjectList<TMonteCarloWorker>.Create(True);
  FHistory := TList<TConvergenceEntry>.Create;
  FDrainBuffer := TList<TSamplePoint>.Create;
  FPlotBitmap := TBitmap.Create(PLOT_BITMAP_SIZE, PLOT_BITMAP_SIZE);
  FMaxVisualDots := 40000;
  FUpdateTimer := TTimer.Create(Self);
  FUpdateTimer.Enabled := False;
  FUpdateTimer.Interval := UI_UPDATE_INTERVAL_MS;
  FUpdateTimer.OnTimer := HandleTimerTick;
  ClearPlotBitmap;
  BuildUI;
  OnResize := HandleFormResize;
  HandleFormResize(Self);
  UpdateButtonStates;
  SetStatus('READY', COL_BTN_RESET);
end;

destructor TPiEstimatorForm.Destroy;
begin
  StopSimulation(False);
  FUpdateTimer.Free;
  FWorkers.Free;
  FPlotBitmap.Free;
  FDrainBuffer.Free;
  FHistory.Free;
  FSimState.Free;
  inherited Destroy;
end;
{-------------------------------------------------------------------------------
UI Factory Helpers
-------------------------------------------------------------------------------}
function TPiEstimatorForm.CreateCard(AParent: TFmxObject; AAlign: TAlignLayout; AHeight, AWidth: Single):
  TRectangle;
begin
  Result := TRectangle.Create(Self);
  Result.Parent := AParent;
  Result.Align := AAlign;
  if AHeight > 0 then Result.Height := AHeight;
  if AWidth > 0 then Result.Width := AWidth;
  Result.Fill.Kind := TBrushKind.Solid;
  Result.Fill.Color := COL_CARD_BG;
  Result.Stroke.Kind := TBrushKind.Solid;
  Result.Stroke.Color := COL_CARD_BORDER;
  Result.Stroke.Thickness := 1;
  Result.XRadius := 12;
  Result.YRadius := 12;
  Result.Padding.Rect := TRectF.Create(14, 12, 14, 12);
end;

function TPiEstimatorForm.CreateStyledLabel(AParent: TFmxObject; const AText: string; AFontSize: Single;
  AColor: TAlphaColor; ABold: Boolean; AAlign: TAlignLayout): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := AParent;
  Result.Align := AAlign;
  Result.Text := AText;
  // Remove styled settings so custom font color, size, and style take effect
  Result.StyledSettings := Result.StyledSettings - [TStyledSetting.FontColor, TStyledSetting.Size,
    TStyledSetting.Style];
  Result.TextSettings.FontColor := AColor;
  Result.TextSettings.Font.Size := AFontSize;
  if ABold then Result.TextSettings.Font.Style := [TFontStyle.fsBold]
  else Result.TextSettings.Font.Style := [];
end;

function TPiEstimatorForm.CreateMetricTile(AParent: TFmxObject; const ATitle, AInitialVal: string;
  AValueColor: TAlphaColor; out AValueLabel: TLabel): TRectangle;

var

  TitleLbl: TLabel;
begin
  Result := TRectangle.Create(Self);
  Result.Parent := AParent;
  Result.Fill.Kind := TBrushKind.Solid;
  Result.Fill.Color := COL_SUB_BG;
  Result.Stroke.Kind := TBrushKind.Solid;
  Result.Stroke.Color := COL_CARD_BORDER;
  Result.Stroke.Thickness := 1;
  Result.XRadius := 8;
  Result.YRadius := 8;
  Result.Padding.Rect := TRectF.Create(10, 6, 10, 6);
  TitleLbl := CreateStyledLabel(Result, ATitle, 11, COL_TEXT_MUTED, True, TAlignLayout.Top);
  TitleLbl.Height := 16;
  AValueLabel := CreateStyledLabel(Result, AInitialVal, 16, AValueColor, True, TAlignLayout.Client);
  AValueLabel.TextSettings.VertAlign := TTextAlign.Center;
end;

function TPiEstimatorForm.CreateActionButton(AParent: TFmxObject; const ACaption: string; AColor:
  TAlphaColor; AOnClick: TNotifyEvent): TRectangle;

var

  Lbl: TLabel;
begin
  Result := TRectangle.Create(Self);
  Result.Parent := AParent;
  Result.Fill.Kind := TBrushKind.Solid;
  Result.Fill.Color := AColor;
  Result.Stroke.Kind := TBrushKind.None;
  Result.XRadius := 8;
  Result.YRadius := 8;
  Result.Cursor := crHandPoint;
  Result.HitTest := True;
  Result.OnClick := AOnClick;
  Result.OnMouseEnter := HandleButtonMouseEnter;
  Result.OnMouseLeave := HandleButtonMouseLeave;
  Lbl := CreateStyledLabel(Result, ACaption, 13, COL_TEXT_PRIMARY, True, TAlignLayout.Client);
  Lbl.TextSettings.HorzAlign := TTextAlign.Center;
  Lbl.TextSettings.VertAlign := TTextAlign.Center;
  Lbl.HitTest := False;
end;
{-------------------------------------------------------------------------------
Main UI Construction
-------------------------------------------------------------------------------}
procedure TPiEstimatorForm.BuildUI;

var

  MainBody: TLayout;
begin
  FRootLayout := TLayout.Create(Self);
  FRootLayout.Parent := Self;
  FRootLayout.Align := TAlignLayout.Client;
  FRootLayout.Padding.Rect := TRectF.Create(16, 14, 16, 16);
  BuildHeader(FRootLayout);
  MainBody := TLayout.Create(Self);
  MainBody.Parent := FRootLayout;
  MainBody.Align := TAlignLayout.Client;
  MainBody.Margins.Top := 12;
  BuildSidebarPane(MainBody);
  BuildVisualizationPane(MainBody);
end;

procedure TPiEstimatorForm.BuildHeader(AParent: TFmxObject);

var

  HeaderCard: TRectangle;
  TitleCol: TLayout;
  TitleLbl, SubLbl: TLabel;
begin
  HeaderCard := CreateCard(AParent, TAlignLayout.Top, 64);
  HeaderCard.Padding.Rect := TRectF.Create(18, 10, 18, 10);
  // Status badge on the right
  FStatusBadge := TRectangle.Create(Self);
  FStatusBadge.Parent := HeaderCard;
  FStatusBadge.Align := TAlignLayout.Right;
  FStatusBadge.Width := 116;
  FStatusBadge.Margins.Top := 6;
  FStatusBadge.Margins.Bottom := 6;
  FStatusBadge.XRadius := 14;
  FStatusBadge.YRadius := 14;
  FStatusBadge.Stroke.Kind := TBrushKind.None;
  FStatusBadge.Fill.Color := COL_BTN_RESET;
  FStatusLabel := CreateStyledLabel(FStatusBadge, 'READY', 12, COL_TEXT_PRIMARY, True, TAlignLayout.Client);
  FStatusLabel.TextSettings.HorzAlign := TTextAlign.Center;
  FStatusLabel.TextSettings.VertAlign := TTextAlign.Center;
  TitleCol := TLayout.Create(Self);
  TitleCol.Parent := HeaderCard;
  TitleCol.Align := TAlignLayout.Client;
  TitleLbl := CreateStyledLabel(TitleCol, 'Monte Carlo Pi Estimator', 20, COL_TEXT_PRIMARY, True,
    TAlignLayout.Top);
  TitleLbl.Height := 24;
  SubLbl := CreateStyledLabel(TitleCol,
    'Multithreaded Stochastic Simulation & Real-Time Convergence Explorer', 12, COL_TEXT_MUTED, False,
    TAlignLayout.Client);
  SubLbl.TextSettings.VertAlign := TTextAlign.Center;
end;

procedure TPiEstimatorForm.BuildVisualizationPane(AParent: TFmxObject);

var

  LeftCol: TLayout;
  DartCard, ChartCard, DartHeader, ChartHeader: TRectangle;
  DartTitle, ChartTitle, LegendLbl: TLabel;
begin
  LeftCol := TLayout.Create(Self);
  LeftCol.Parent := AParent;
  LeftCol.Align := TAlignLayout.Client;
  FVisualizationColumn := LeftCol;
  LeftCol.Margins.Right := 14;
  // Bottom Card: Convergence Chart
  ChartCard := CreateCard(LeftCol, TAlignLayout.Bottom, 210);
  FChartCard := ChartCard;
  ChartCard.Margins.Top := 12;
  ChartHeader := TRectangle.Create(Self);
  ChartHeader.Parent := ChartCard;
  ChartHeader.Align := TAlignLayout.Top;
  ChartHeader.Height := 48;
  ChartHeader.Fill.Kind := TBrushKind.None;
  ChartHeader.Stroke.Kind := TBrushKind.None;
  ChartTitle := CreateStyledLabel(ChartHeader, 'Convergence Over Time (Estimated Pi vs. True Pi)', 13,
    COL_TEXT_PRIMARY, True, TAlignLayout.Top);
  ChartTitle.Height := 24;
  ChartTitle.WordWrap := False;
  LegendLbl := CreateStyledLabel(ChartHeader, 'Amber: Estimate   |   Green Dashed: 3.14159265...', 11,
    COL_TEXT_MUTED, False, TAlignLayout.Client);
  LegendLbl.WordWrap := False;
  FChartPaintBox := TPaintBox.Create(Self);
  FChartPaintBox.Parent := ChartCard;
  FChartPaintBox.Align := TAlignLayout.Client;
  FChartPaintBox.Margins.Top := 6;
  FChartPaintBox.OnPaint := HandleChartPaint;
  // Top/Main Card: Monte Carlo Unit Square & Quarter Circle Dartboard
  DartCard := CreateCard(LeftCol, TAlignLayout.Client);
  DartHeader := TRectangle.Create(Self);
  DartHeader.Parent := DartCard;
  DartHeader.Align := TAlignLayout.Top;
  DartHeader.Height := 48;
  DartHeader.Fill.Kind := TBrushKind.None;
  DartHeader.Stroke.Kind := TBrushKind.None;
  DartTitle := CreateStyledLabel(DartHeader,
    'Unit Square [0, 1] x [0, 1]  —  Quarter Circle (x^2 + y^2 <= 1)', 13, COL_TEXT_PRIMARY, True,
    TAlignLayout.Top);
  DartTitle.Height := 24;
  DartTitle.WordWrap := False;
  FPlotCountLabel := CreateStyledLabel(DartHeader, 'Plotted: 0 dots', 11, COL_TEXT_MUTED, False,
    TAlignLayout.Client);
  FPlotCountLabel.WordWrap := False;
  FDartboardPaintBox := TPaintBox.Create(Self);
  FDartboardPaintBox.Parent := DartCard;
  FDartboardPaintBox.Align := TAlignLayout.Client;
  FDartboardPaintBox.Margins.Top := 6;
  FDartboardPaintBox.OnPaint := HandleDartboardPaint;
end;

procedure TPiEstimatorForm.BuildSidebarPane(AParent: TFmxObject);

var

  RightCol: TLayout;
  MetricsCard, TabsCard, HeroBox: TRectangle;
  HeroCaption: TLabel;
  GridLayout: TGridPanelLayout;
  Tile1, Tile2, Tile3, Tile4, Tile5, Tile6: TRectangle;
  Tabs: TTabControl;
  TabConfig, TabExplain: TTabItem;
begin
  RightCol := TLayout.Create(Self);
  RightCol.Parent := AParent;
  RightCol.Align := TAlignLayout.Right;
  RightCol.Width := 430;
  // Top Card: Live Telemetry Metrics
  MetricsCard := CreateCard(RightCol, TAlignLayout.Top, 286);
  HeroBox := TRectangle.Create(Self);
  HeroBox.Parent := MetricsCard;
  HeroBox.Align := TAlignLayout.Top;
  HeroBox.Height := 82;
  HeroBox.Fill.Kind := TBrushKind.Solid;
  HeroBox.Fill.Color := COL_SUB_BG;
  HeroBox.Stroke.Kind := TBrushKind.Solid;
  HeroBox.Stroke.Color := COL_ACCENT_IN;
  HeroBox.Stroke.Thickness := 1.2;
  HeroBox.XRadius := 10;
  HeroBox.YRadius := 10;
  HeroBox.Padding.Rect := TRectF.Create(14, 8, 14, 8);
  HeroCaption := CreateStyledLabel(HeroBox, 'ESTIMATED PI  (4 * Inside / Total)', 11, COL_ACCENT_IN, True,
    TAlignLayout.MostTop);
  HeroCaption.Height := 16;
  FEstPiLabel := CreateStyledLabel(HeroBox, '0.0000000000', 28, COL_TEXT_PRIMARY, True, TAlignLayout.Top);
  FEstPiLabel.Height := 34;
  FTruePiLabel := CreateStyledLabel(HeroBox, Format('True Pi: %.12f', [Pi]), 11, COL_ACCENT_TRUE, False,
    TAlignLayout.Client);
  // 2x3 Grid of secondary metrics
  GridLayout := TGridPanelLayout.Create(Self);
  GridLayout.Parent := MetricsCard;
  GridLayout.Align := TAlignLayout.Client;
  GridLayout.Margins.Top := 10;
  GridLayout.ColumnCollection.BeginUpdate;
  try
    GridLayout.ColumnCollection.Clear;
    with GridLayout.ColumnCollection.Add do
      begin
        SizeStyle := TGridPanelLayout.TSizeStyle.Percent;
        Value := 50;
      end;
    with GridLayout.ColumnCollection.Add do
      begin
        SizeStyle := TGridPanelLayout.TSizeStyle.Percent;
        Value := 50;
      end;
  finally
    GridLayout.ColumnCollection.EndUpdate;
  end;
GridLayout.RowCollection.BeginUpdate;
try
  GridLayout.RowCollection.Clear;
  with GridLayout.RowCollection.Add do
    begin
      SizeStyle := TGridPanelLayout.TSizeStyle.Percent;
      Value := 33.33;
    end;
  with GridLayout.RowCollection.Add do
    begin
      SizeStyle := TGridPanelLayout.TSizeStyle.Percent;
      Value := 33.33;
    end;
  with GridLayout.RowCollection.Add do
    begin
      SizeStyle := TGridPanelLayout.TSizeStyle.Percent;
      Value := 33.34;
    end;
finally
  GridLayout.RowCollection.EndUpdate;
end;
Tile1 := CreateMetricTile(GridLayout, 'TOTAL POINTS', '0', COL_TEXT_PRIMARY, FTotalPtsLabel);
Tile2 := CreateMetricTile(GridLayout, 'INSIDE CIRCLE', '0', COL_ACCENT_IN, FInsidePtsLabel);
Tile3 := CreateMetricTile(GridLayout, 'ABSOLUTE ERROR', '—', COL_ACCENT_OUT, FAbsErrorLabel);
Tile4 := CreateMetricTile(GridLayout, 'RELATIVE ERROR', '—', COL_ACCENT_CHART, FRelErrorLabel);
Tile5 := CreateMetricTile(GridLayout, 'THROUGHPUT', '0 /s', COL_ACCENT_TRUE, FSpeedLabel);
Tile6 := CreateMetricTile(GridLayout, 'ELAPSED TIME', '0.00 s', COL_TEXT_PRIMARY, FElapsedLabel);
Tile1.Align := TAlignLayout.Client;
Tile1.Margins.Rect := TRectF.Create(0, 0, 4, 4);
Tile2.Align := TAlignLayout.Client;
Tile2.Margins.Rect := TRectF.Create(4, 0, 0, 4);
Tile3.Align := TAlignLayout.Client;
Tile3.Margins.Rect := TRectF.Create(0, 2, 4, 2);
Tile4.Align := TAlignLayout.Client;
Tile4.Margins.Rect := TRectF.Create(4, 2, 0, 2);
Tile5.Align := TAlignLayout.Client;
Tile5.Margins.Rect := TRectF.Create(0, 4, 4, 0);
Tile6.Align := TAlignLayout.Client;
Tile6.Margins.Rect := TRectF.Create(4, 4, 0, 0);
// Bottom Card: TabControl for Configuration & Educational Explanation
TabsCard := CreateCard(RightCol, TAlignLayout.Client);
TabsCard.Margins.Top := 12;
Tabs := TTabControl.Create(Self);
Tabs.Parent := TabsCard;
Tabs.Align := TAlignLayout.Client;
TabConfig := TTabItem.Create(Tabs);
TabConfig.Parent := Tabs;
TabConfig.Text := 'Simulation Controls';
TabExplain := TTabItem.Create(Tabs);
TabExplain.Parent := Tabs;
TabExplain.Text := 'How Monte Carlo Works';
BuildConfigTab(TabConfig);
BuildExplanationTab(TabExplain);
end;

procedure TPiEstimatorForm.BuildConfigTab(AParent: TFmxObject);

var

  Container: TRectangle;
  BtnBar: TLayout;
  DefaultThreads: Integer;
  NextRowY: Single;
function AddSpinRow(const ACaption: string; AMin, AMax, AVal, AInc: Double; AValueType: TNumValueType =
  TNumValueType.Integer): TSpinBox;

var

  Row: TLayout;
  Lbl: TLabel;
begin
  Row := TLayout.Create(Self);
  Row.Parent := Container;
  Row.Position.Y := NextRowY;
  NextRowY := NextRowY + 40;
  Row.Align := TAlignLayout.Top;
  Row.Height := 34;
  Row.Margins.Top := 6;
  Result := TSpinBox.Create(Self);
  Result.Parent := Row;
  Result.Align := TAlignLayout.Right;
  Result.Width := 130;
  Result.ValueType := AValueType;
  Result.Min := AMin;
  Result.Max := AMax;
  Result.Increment := AInc;
  Result.Value := AVal;
  Lbl := CreateStyledLabel(Row, ACaption, 12, COL_TEXT_PRIMARY, False,
    TAlignLayout.Client);
  Lbl.Margins.Right := 8;
  Lbl.WordWrap := True;
  Lbl.TextSettings.VertAlign := TTextAlign.Center;
end;

var

  PlotRow: TLayout;
  PlotLbl: TLabel;
begin
  Container := TRectangle.Create(Self);
  Container.Fill.Color := COL_CARD_BG;
  Container.Stroke.Kind := TBrushKind.None;
  Container.Parent := AParent;
  Container.Align := TAlignLayout.Client;
  Container.Padding.Rect := TRectF.Create(4, 8, 4, 4);
  NextRowY := 0;
  DefaultThreads := Max(1, TThread.ProcessorCount - 1);
  FSpinThreads := AddSpinRow( Format('Worker Threads (CPU Cores: %d)', [TThread.ProcessorCount]), 1, Max(4,
    TThread.ProcessorCount * 2), DefaultThreads, 1);
  FSpinDelay := AddSpinRow('Delay per batch (ms, 0 = full speed)', 0, MAX_DELAY_MS, 0, 10);
  FSpinDelay.OnChange := HandleDelayChange;
  FSpinVisualCap := AddSpinRow('Visual Dot Cap on Dartboard', 1000, 300000, 100000, 5000);
  // Checkbox row for toggling visual plotting
  PlotRow := TLayout.Create(Self);
  PlotRow.Parent := Container;
  PlotRow.Position.Y := NextRowY;
  PlotRow.Align := TAlignLayout.Top;
  PlotRow.Height := 32;
  PlotRow.Margins.Top := 8;
  FChkEnablePlot := TCheckBox.Create(Self);
  FChkEnablePlot.Parent := PlotRow;
  FChkEnablePlot.Align := TAlignLayout.Left;
  FChkEnablePlot.Width := 26;
  FChkEnablePlot.IsChecked := True;
  FChkEnablePlot.OnChange := HandleEnablePlotChange;
  PlotLbl := CreateStyledLabel(PlotRow, 'Plot live sample dots (uncheck for pure compute speed)', 12,
    COL_TEXT_MUTED, False, TAlignLayout.Client);
  PlotLbl.WordWrap := True;
  PlotLbl.TextSettings.VertAlign := TTextAlign.Center;
  // Action Buttons Bar docked to bottom
  BtnBar := TLayout.Create(Self);
  BtnBar.Parent := Container;
  BtnBar.Align := TAlignLayout.Bottom;
  BtnBar.Height := 44;
  BtnBar.Margins.Top := 10;
  FBtnStart := CreateActionButton(BtnBar, 'START', COL_ACCENT_TRUE, HandleStartClick);
  FBtnStart.Align := TAlignLayout.Left;
  FBtnStart.Width := 124;
  FBtnStart.Margins.Right := 8;
  FBtnStop := CreateActionButton(BtnBar, 'STOP', COL_BTN_STOP, HandleStopClick);
  FBtnStop.Align := TAlignLayout.Left;
  FBtnStop.Width := 124;
  FBtnStop.Margins.Right := 8;
  FBtnReset := CreateActionButton(BtnBar, 'RESET', COL_BTN_RESET, HandleResetClick);
  FBtnReset.Align := TAlignLayout.Client;
end;

procedure TPiEstimatorForm.BuildExplanationTab(AParent: TFmxObject);

var

  Background: TRectangle;
  Scroll: TVertScrollBox;
  NextSectionY: Single;
procedure AddSection(const ATitle, ABody: string; AAccent: TAlphaColor);

var

  Box: TRectangle;
  TitleLbl, BodyLbl: TLabel;
begin
  Box := TRectangle.Create(Self);
  Box.Parent := Scroll;
  Box.Position.Y := NextSectionY;
  Box.Align := TAlignLayout.Top;
  Box.Margins.Top := 8;
  Box.Fill.Kind := TBrushKind.Solid;
  Box.Fill.Color := COL_SUB_BG;
  Box.Stroke.Kind := TBrushKind.Solid;
  Box.Stroke.Color := COL_CARD_BORDER;
  Box.XRadius := 8;
  Box.YRadius := 8;
  Box.Padding.Rect := TRectF.Create(12, 10, 12, 10);
  TitleLbl := CreateStyledLabel(Box, ATitle, 13, AAccent, True, TAlignLayout.MostTop);
  TitleLbl.Height := 36;
  TitleLbl.WordWrap := True;

  BodyLbl := CreateStyledLabel(Box, ABody, 12, COL_TEXT_PRIMARY, False,
             TAlignLayout.Top);
  BodyLbl.WordWrap := True;
  BodyLbl.AutoSize := True;
  BodyLbl.Margins.Top := 4;

  // Estimate comfortable height based on line count and word wrap
  Box.Height := 60 + Max(36, (Length(ABody) div 44 + 1) * 18);
  NextSectionY := NextSectionY + Box.Height + 8;
end;
begin
  Background := TRectangle.Create(Self);
  Background.Parent := AParent;
  Background.Align := TAlignLayout.Client;
  Background.Fill.Color := COL_CARD_BG;
  Background.Stroke.Kind := TBrushKind.None;
  NextSectionY := 0;
  Scroll := TVertScrollBox.Create(Self);
  Scroll.Parent := Background;
  Scroll.Align := TAlignLayout.Client;
  Scroll.Padding.Rect := TRectF.Create(4, 4, 8, 8);
  AddSection( '1. The Geometric Idea', 'Imagine throwing random darts uniformly at a 1x1 unit square. ' +
    'Inscribed inside it is a quarter circle of radius r = 1 centered at (0, 0). ' +
    'The square has area 1, while the quarter circle has area (Pi * r^2) / 4 = Pi / 4.', COL_ACCENT_IN);
  AddSection( '2. Estimating Pi from Randomness',
    'A dart at (x, y) lands inside the quarter circle if x^2 + y^2 <= 1. ' +
    'Because darts are uniformly distributed, the probability of landing inside ' +
    'equals the ratio of areas: P(inside) = Pi / 4. Therefore, multiplying the ' +
    'fraction of hits by 4 estimates Pi:  Pi ~= 4 * (Inside / Total).', COL_ACCENT_TRUE);
  AddSection( '3. Convergence & Law of Large Numbers',
    'Monte Carlo error shrinks proportionally to 1 / sqrt(N). This means gaining ' +
    '1 extra decimal digit of precision requires roughly 100x more random samples! ' +
    'Watch the Convergence Chart narrow down as millions of samples accumulate.', COL_ACCENT_CHART);
  AddSection( '4. Multithreaded Delphi Architecture',
    'Each worker thread runs an independent XorShift64* PRNG with zero locking ' +
    'in the inner loop. Workers commit batch totals atomically via TInterlocked.Add, ' +
    'while a UI TTimer periodically refreshes metrics and incrementally renders ' +
    'sampled dots onto an offscreen TBitmap.', COL_ACCENT_OUT);
end;
{-------------------------------------------------------------------------------
Simulation Lifecycle
-------------------------------------------------------------------------------}
procedure TPiEstimatorForm.StartSimulation;

var

  NumThreads, BatchSize, I: Integer;
  MaxPts: Int64;
  BaseSeed: UInt64;
  Worker: TMonteCarloWorker;
begin
  if FIsRunning then Exit;
  // Rectangle buttons do not take focus, so edits may not yet be in Value.
  if not CommitSpinValue(FSpinThreads) then Exit;
  if not CommitSpinValue(FSpinDelay) then Exit;
  if not CommitSpinValue(FSpinVisualCap) then Exit;
  FSimState.SetDelayMs(Round(FSpinDelay.Value));
  NumThreads := Max(1, Round(FSpinThreads.Value));
  BatchSize := BATCH_SIZE_PER_THREAD;
  MaxPts := POINT_LIMIT;
  FMaxVisualDots := Max(1000, Round(FSpinVisualCap.Value));
  // If starting fresh (0 points), configure limits cleanly
  if FSimState.GetTotalPoints = 0 then FSimState.Reset(MaxPts, FChkEnablePlot.IsChecked and (FPlottedDotCount
    < FMaxVisualDots))
  else
    begin
      // Allow resuming with updated limit if current total is already below it
      if (MaxPts > 0) and (FSimState.GetTotalPoints >= MaxPts) then ResetSimulation;
      FSimState.SetCaptureVisuals(FChkEnablePlot.IsChecked and (FPlottedDotCount < FMaxVisualDots));
    end;
  FUpdateTimer.Interval := UI_UPDATE_INTERVAL_MS;
  FWorkers.Clear;
  BaseSeed := UInt64(TStopwatch.GetTimeStamp) xor UInt64($A5A5A5A55A5A5A5A);
  for I := 0 to NumThreads - 1 do
    begin
      Worker := TMonteCarloWorker.Create(FSimState,BatchSize,BaseSeed
        xor(UInt64(I+1)*UInt64($9E3779B97F4A7C15)));
      FWorkers.Add(Worker);
    end;
  FStopwatch := TStopwatch.StartNew;
  FIsRunning := True;
  FUpdateTimer.Enabled := True;
  for Worker in FWorkers do
    Worker.Start;
  SetStatus('RUNNING', COL_ACCENT_TRUE);
  UpdateButtonStates;
end;

procedure TPiEstimatorForm.StopSimulation(ACompleted: Boolean);

var

  Worker: TMonteCarloWorker;
begin
  if not FIsRunning then Exit;
  FUpdateTimer.Enabled := False;
  for Worker in FWorkers do
    Worker.Terminate;
  for Worker in FWorkers do
    Worker.WaitFor;
  FWorkers.Clear;
  if FStopwatch.IsRunning then
    begin
      FStopwatch.Stop;
      FElapsedBeforePauseSec := FElapsedBeforePauseSec + FStopwatch.Elapsed.TotalSeconds;
    end;
  FIsRunning := False;
  RefreshMetricsAndVisuals;
  if ACompleted then SetStatus('COMPLETED', COL_ACCENT_IN)
  else SetStatus('PAUSED', COL_ACCENT_CHART);
  UpdateButtonStates;
end;

procedure TPiEstimatorForm.ResetSimulation;

var

  MaxPts: Int64;
begin
  if FIsRunning then StopSimulation(False);
  MaxPts := POINT_LIMIT;
  FSimState.Reset(MaxPts, FChkEnablePlot.IsChecked);
  FHistory.Clear;
  FElapsedBeforePauseSec := 0.0;
  FPlottedDotCount := 0;
  ClearPlotBitmap;
  FEstPiLabel.Text := '0.0000000000';
  FTotalPtsLabel.Text := '0';
  FInsidePtsLabel.Text := '0';
  FAbsErrorLabel.Text := '—';
  FRelErrorLabel.Text := '—';
  FSpeedLabel.Text := '0 /s';
  FElapsedLabel.Text := '0.00 s';
  FPlotCountLabel.Text := 'Plotted: 0 dots';
  FDartboardPaintBox.Repaint;
  FChartPaintBox.Repaint;
  SetStatus('READY', COL_BTN_RESET);
  UpdateButtonStates;
end;

procedure TPiEstimatorForm.ClearPlotBitmap;
begin
  if FPlotBitmap.Canvas.BeginScene then
    try
      FPlotBitmap.Canvas.Clear(COL_SUB_BG);
    finally
      FPlotBitmap.Canvas.EndScene;
    end;
end;

procedure TPiEstimatorForm.UpdateButtonStates;
begin
  FBtnStart.Enabled := not FIsRunning;
  FBtnStart.Opacity := IfThen(FIsRunning, 0.45, 1.0);
  FBtnStop.Enabled := FIsRunning;
  FBtnStop.Opacity := IfThen(FIsRunning, 1.0, 0.45);
  // Delay remains adjustable while running; structural settings do not.
  FSpinThreads.Enabled := not FIsRunning;
  FSpinVisualCap.Enabled := not FIsRunning;
end;

procedure TPiEstimatorForm.SetStatus(const AText: string; AColor: TAlphaColor);
begin
  FStatusLabel.Text := AText;
  FStatusBadge.Fill.Color := AColor;
end;
{-------------------------------------------------------------------------------
Periodic UI Update & Incremental Dartboard Rendering
-------------------------------------------------------------------------------}
procedure TPiEstimatorForm.RefreshMetricsAndVisuals;

var

  TotalPts, InsidePts: Int64;
  EstPi, AbsErr, RelErr, TotalSec, Rate: Double;
  Entry: TConvergenceEntry;
  Sample: TSamplePoint;
  PX, PY: Single;
  RemainingDots, I, DrawCount: Integer;
begin
  TotalPts := FSimState.GetTotalPoints;
  InsidePts := FSimState.GetInsidePoints;
  TotalSec := FElapsedBeforePauseSec;
  if FIsRunning and FStopwatch.IsRunning then TotalSec := TotalSec + FStopwatch.Elapsed.TotalSeconds;
  if TotalPts > 0 then
    begin
      EstPi := 4.0 * (InsidePts / TotalPts);
      AbsErr := Abs(EstPi - Pi);
      RelErr := (AbsErr / Pi) * 100.0;
      FEstPiLabel.Text := Format('%.10f', [EstPi]);
      FTotalPtsLabel.Text := FormatLargeInt(TotalPts);
      FInsidePtsLabel.Text := FormatLargeInt(InsidePts);
      FAbsErrorLabel.Text := Format('%.8f', [AbsErr]);
      FRelErrorLabel.Text := Format('%.5f%%', [RelErr]);

      if TotalSec > 0.001 then
        Rate := TotalPts / TotalSec
      else
        Rate := 0;
      FSpeedLabel.Text := FormatRate(Rate);
      FElapsedLabel.Text := Format('%.2f s', [TotalSec]);

      // Record convergence point if new samples arrived
      if (FHistory.Count = 0) or (FHistory.Last.TotalPoints <> TotalPts) then
        begin
          Entry.TotalPoints := TotalPts;
          Entry.EstimatedPi := EstPi;
          FHistory.Add(Entry);
          if FHistory.Count > MAX_HISTORY_POINTS then
            FHistory.Delete(0);
        end;
    end;
  // Drain sampled points and draw incrementally onto offscreen bitmap
  FSimState.DrainSamples(FDrainBuffer);
  if (FDrainBuffer.Count > 0) and FChkEnablePlot.IsChecked and (FPlottedDotCount < FMaxVisualDots) then
    begin
      RemainingDots := FMaxVisualDots - FPlottedDotCount;
      DrawCount := Min(FDrainBuffer.Count, RemainingDots);
      if FPlotBitmap.Canvas.BeginScene then
        try
          FPlotBitmap.Canvas.Fill.Kind := TBrushKind.Solid;
          for I := 0 to DrawCount - 1 do
            begin
              Sample := FDrainBuffer[I];
              PX := Sample.X * (PLOT_BITMAP_SIZE - 2);
              PY := (1.0 - Sample.Y) * (PLOT_BITMAP_SIZE - 2);

              if Sample.Inside then
                FPlotBitmap.Canvas.Fill.Color := COL_ACCENT_IN
              else
                FPlotBitmap.Canvas.Fill.Color := COL_ACCENT_OUT;

              FPlotBitmap.Canvas.FillRect(TRectF.Create(PX, PY, PX + 2.2, PY + 2.2),
              0, 0, [], 0.85);
            end;
          Inc(FPlottedDotCount, DrawCount);
        finally
          FPlotBitmap.Canvas.EndScene;
        end;

  if FPlottedDotCount >= FMaxVisualDots then
    begin
      // Stop capturing visual points once dartboard cap is reached
      FSimState.SetCaptureVisuals(False);
      FPlotCountLabel.Text := Format('Plotted: %s dots (cap reached)',
                              [FormatLargeInt(FPlottedDotCount)]);
    end
  else
    FPlotCountLabel.Text := Format('Plotted: %s dots',
                            [FormatLargeInt(FPlottedDotCount)]);
    end;
FDartboardPaintBox.Repaint;
FChartPaintBox.Repaint;
end;
{-------------------------------------------------------------------------------
Event Handlers
-------------------------------------------------------------------------------}
procedure TPiEstimatorForm.HandleStartClick(Sender: TObject);
begin
  StartSimulation;
end;

procedure TPiEstimatorForm.HandleStopClick(Sender: TObject);
begin
  StopSimulation(False);
end;

procedure TPiEstimatorForm.HandleResetClick(Sender: TObject);
begin
  ResetSimulation;
end;

procedure TPiEstimatorForm.HandleEnablePlotChange(Sender: TObject);
begin
  FSimState.SetCaptureVisuals( FChkEnablePlot.IsChecked and (FPlottedDotCount < FMaxVisualDots));
end;

function TPiEstimatorForm.CommitSpinValue(ASpin: TSpinBox): Boolean;
var
  EnteredValue: Double;
begin
  Result := TryStrToFloat(Trim(ASpin.Text), EnteredValue);
  if Result then
    Result := not IsNan(EnteredValue) and not IsInfinite(EnteredValue);
  if not Result then
  begin
    ASpin.SetFocus;
    ShowMessage('Please enter a valid number.');
    Exit;
  end;
  ASpin.Value := Round(EnsureRange(EnteredValue, ASpin.Min, ASpin.Max));
  ASpin.Text := IntToStr(Round(ASpin.Value));
end;

procedure TPiEstimatorForm.HandleDelayChange(Sender: TObject);
begin
  FSimState.SetDelayMs(Round(FSpinDelay.Value));
end;

procedure TPiEstimatorForm.HandleFormResize(Sender: TObject);
var
  ChartParent: TFmxObject;
begin
  if not Assigned(FChartCard) then Exit;
  // Preserve room for telemetry and controls above the chart on larger windows.
  if (ClientWidth >= FULL_WIDTH_CHART_MIN_WIDTH) and
     (ClientHeight >= FULL_WIDTH_CHART_MIN_HEIGHT) then
    ChartParent := FRootLayout
  else
    ChartParent := FVisualizationColumn;
  if FChartCard.Parent <> ChartParent then
  begin
    FChartCard.Align := TAlignLayout.None;
    FChartCard.Parent := ChartParent;
    FChartCard.Height := 210;
    FChartCard.Align := TAlignLayout.Bottom;
  end;
end;

procedure TPiEstimatorForm.HandleButtonMouseEnter(Sender: TObject);

var

  Btn: TRectangle;
begin
  if Sender is TRectangle then
    begin
      Btn := TRectangle(Sender);
      if Btn.Enabled then Btn.Opacity := 0.85;
    end;
end;

procedure TPiEstimatorForm.HandleButtonMouseLeave(Sender: TObject);

var

  Btn: TRectangle;
begin
  if Sender is TRectangle then
    begin
      Btn := TRectangle(Sender);
      if Btn.Enabled then Btn.Opacity := 1.0;
    end;
end;

procedure TPiEstimatorForm.HandleTimerTick(Sender: TObject);
begin
  RefreshMetricsAndVisuals;
  // Automatically transition to COMPLETED when point limit is reached
  if FIsRunning and FSimState.IsLimitReached then StopSimulation(True);
end;
{-------------------------------------------------------------------------------
Custom Vector Rendering: Dartboard & Convergence Chart
-------------------------------------------------------------------------------}
procedure TPiEstimatorForm.HandleDartboardPaint(Sender: TObject; Canvas: TCanvas);

var

  Bounds, SquareRect, SrcRect: TRectF;
  Side, Pad, Step: Single;
  I: Integer;
begin
  Bounds := FDartboardPaintBox.LocalRect;
  Pad := 26;
  Side := Min(Bounds.Width - Pad * 2, Bounds.Height - Pad * 2);
  if Side < 40 then Exit;
  // Keep the unit square strictly 1:1 aspect ratio and centered
  SquareRect := TRectF.Create( Bounds.Left + (Bounds.Width - Side) * 0.5, Bounds.Top + (Bounds.Height - Side)
    * 0.5, Bounds.Left + (Bounds.Width + Side) * 0.5, Bounds.Top + (Bounds.Height + Side) * 0.5);
  // Draw offscreen dot bitmap
  SrcRect := TRectF.Create(0, 0, FPlotBitmap.Width, FPlotBitmap.Height);
  Canvas.DrawBitmap(FPlotBitmap, SrcRect, SquareRect, 1.0, True);
  // Draw subtle 4x4 reference grid
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := TAlphaColor($4094A3B8);
  Canvas.Stroke.Thickness := 1;
  Canvas.Stroke.Dash := TStrokeDash.Dash;
  Step := Side / 4.0;
  for I := 1 to 3 do
    begin
      Canvas.DrawLine( TPointF.Create(SquareRect.Left + Step * I, SquareRect.Top),
        TPointF.Create(SquareRect.Left + Step * I, SquareRect.Bottom), 1.0);
      Canvas.DrawLine( TPointF.Create(SquareRect.Left, SquareRect.Top + Step * I),
        TPointF.Create(SquareRect.Right, SquareRect.Top + Step * I), 1.0);
    end;
  Canvas.Stroke.Dash := TStrokeDash.Solid;
  // Draw crisp quarter-circle arc (centered at bottom-left, sweeping 270 -> 360 deg)
  Canvas.Stroke.Color := COL_TEXT_PRIMARY;
  Canvas.Stroke.Thickness := 2.2;
  Canvas.DrawArc( TPointF.Create(SquareRect.Left, SquareRect.Bottom), TPointF.Create(Side, Side), 270, 90,
    0.95);
  // Draw unit square border
  Canvas.Stroke.Color := COL_CARD_BORDER;
  Canvas.Stroke.Thickness := 1.5;
  Canvas.DrawRect(SquareRect, 0, 0, [], 1.0);
  // Draw axis labels
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := COL_TEXT_MUTED;
  Canvas.Font.Size := 11;
  Canvas.FillText( TRectF.Create(SquareRect.Left - 18, SquareRect.Bottom + 2, SquareRect.Left + 24,
    SquareRect.Bottom + 18), '(0,0)', False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
  Canvas.FillText( TRectF.Create(SquareRect.Right - 24, SquareRect.Bottom + 2, SquareRect.Right + 16,
    SquareRect.Bottom + 18), '(1,0)', False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);
  Canvas.FillText( TRectF.Create(SquareRect.Left - 24, SquareRect.Top - 18, SquareRect.Left + 24,
    SquareRect.Top - 2), '(0,1)', False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
end;

procedure TPiEstimatorForm.HandleChartPaint(Sender: TObject; Canvas: TCanvas);

var

  Bounds, PlotRect: TRectF;
  MinY, MaxY, MaxDev, Dev, SpanY: Double;
  I: Integer;
  X1, Y1, X2, Y2, TruePiY: Single;
  Path: TPathData;
begin
  Bounds := FChartPaintBox.LocalRect;
  PlotRect := TRectF.Create(Bounds.Left + 76, Bounds.Top + 10, Bounds.Right - 14, Bounds.Bottom - 18);
  // Recessed chart background
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := COL_SUB_BG;
  Canvas.FillRect(PlotRect, 6, 6, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := COL_CARD_BORDER;
  Canvas.Stroke.Thickness := 1;
  Canvas.DrawRect(PlotRect, 6, 6, AllCorners, 1.0);
  // Dynamic symmetric Y-axis centered on True Pi
  // Fit the visible estimates instead of hiding small errors in a fixed range.
  MaxDev := 0;
  for I := 0 to FHistory.Count - 1 do
    begin
      Dev := Abs(FHistory[I].EstimatedPi - Pi);
      if Dev > MaxDev then MaxDev := Dev;
    end;
  MaxDev := Max(1.0e-8, MaxDev * 1.15);
  MinY := Pi - MaxDev;
  MaxY := Pi + MaxDev;
  SpanY := MaxY - MinY;
  // Draw True Pi reference line in the vertical center
  TruePiY := PlotRect.Top + PlotRect.Height * 0.5;
  Canvas.Stroke.Color := COL_ACCENT_TRUE;
  Canvas.Stroke.Thickness := 1.4;
  Canvas.Stroke.Dash := TStrokeDash.Dash;
  Canvas.DrawLine( TPointF.Create(PlotRect.Left + 2, TruePiY), TPointF.Create(PlotRect.Right - 2, TruePiY),
    0.9);
  Canvas.Stroke.Dash := TStrokeDash.Solid;
  // Y-axis tick labels
  Canvas.Fill.Color := COL_TEXT_MUTED;
  Canvas.Font.Size := 10;
  Canvas.FillText( TRectF.Create(Bounds.Left, PlotRect.Top - 6, PlotRect.Left - 6, PlotRect.Top + 12),
    Format('%.8f', [MaxY]), False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);
  Canvas.Fill.Color := COL_ACCENT_TRUE;
  Canvas.FillText( TRectF.Create(Bounds.Left, TruePiY - 8, PlotRect.Left - 6, TruePiY + 8), Format('%.8f', [Pi]), False,
    1.0, [], TTextAlign.Trailing, TTextAlign.Center);
  Canvas.Fill.Color := COL_TEXT_MUTED;
  Canvas.FillText( TRectF.Create(Bounds.Left, PlotRect.Bottom - 12, PlotRect.Left - 6, PlotRect.Bottom + 6),
    Format('%.8f', [MinY]), False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);
  if FHistory.Count < 2 then
    begin
      Canvas.Fill.Color := COL_TEXT_MUTED;
      Canvas.Font.Size := 12;
      Canvas.FillText(PlotRect, 'Press START to watch Pi converge in real time...', False, 0.8, [],
        TTextAlign.Center, TTextAlign.Center);
      Exit;
    end;
  // Plot convergence curve using TPathData for smooth anti-aliased rendering
  Path := TPathData.Create;
  try
    for I := 0 to FHistory.Count - 1 do
      begin
        X1 := PlotRect.Left + 4 + (I / (FHistory.Count - 1)) * (PlotRect.Width - 8);
        Y1 := PlotRect.Bottom - ((FHistory[I].EstimatedPi - MinY) / SpanY) * PlotRect.Height;
        Y1 := EnsureRange(Y1, PlotRect.Top + 2, PlotRect.Bottom - 2);
        if I = 0 then
          Path.MoveTo(TPointF.Create(X1, Y1))
        else
          Path.LineTo(TPointF.Create(X1, Y1));
      end;

    Canvas.Stroke.Color := COL_ACCENT_CHART;
    Canvas.Stroke.Thickness := 2.0;
    Canvas.DrawPath(Path, 1.0);

    // Highlight latest estimate with a glowing dot
    X2 := PlotRect.Right - 4;
    Y2 := PlotRect.Bottom - ((FHistory.Last.EstimatedPi - MinY) / SpanY) * PlotRect.Height;
    Y2 := EnsureRange(Y2, PlotRect.Top + 2, PlotRect.Bottom - 2);
    Canvas.Fill.Color := COL_ACCENT_CHART;
    Canvas.FillEllipse(TRectF.Create(X2 - 3.5, Y2 - 3.5, X2 + 3.5, Y2 + 3.5), 1.0);
  finally
    Path.Free;
  end;
end;
{===============================================================================
Application Entry Point
===============================================================================}

var

  MainForm: TPiEstimatorForm;
begin
  ReportMemoryLeaksOnShutdown := True;
  Application.Initialize;
  MainForm := TPiEstimatorForm.CreateNew(Application);
  Application.MainForm := MainForm;
  MainForm.Show;
  Application.Run;
end.
