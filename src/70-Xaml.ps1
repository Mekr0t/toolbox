# =============================================================================
#  Toolbox :: WPF layout
# =============================================================================
# Written in English: the English text is the key of its translation
# (74-Language.ps1). An element with x:Uid="fixed" is not translated.
# "@name@" is replaced by the icon of that name (69-Icons.ps1).

$XamlHead = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Toolbox" Width="1280" Height="800" MinWidth="960" MinHeight="640"
        WindowStartupLocation="CenterScreen" Background="{DynamicResource Side}"
        Foreground="{DynamicResource Fg}" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14"
        TextOptions.TextFormattingMode="Display" UseLayoutRounding="True">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="48" ResizeBorderThickness="6" GlassFrameThickness="0,0,0,1"
                  CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
'@

$XamlFrame = @'
  </Window.Resources>
  <Grid x:Name="Root" Background="{DynamicResource Side}">
    <Grid.RowDefinitions>
      <RowDefinition Height="48"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>

    <!-- ============ title bar ============ -->
    <DockPanel Grid.Row="0" LastChildFill="False">
      <Button x:Name="BtnMenu" DockPanel.Dock="Left" Style="{StaticResource Caption}" Width="40" Height="36"
              Margin="8,0,12,0" AutomationProperties.Name="Collapse menu" ToolTip="Collapse menu">
        <Viewbox Width="20" Height="20"><Canvas Width="20" Height="20"><Path Data="@navigation@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
      </Button>
      <Viewbox DockPanel.Dock="Left" Width="22" Height="22" Margin="0,0,12,0">
        <Canvas Width="32" Height="32">
          <Path Data="@logo:Handle@" Stroke="{DynamicResource Logo2}" StrokeThickness="3"/>
          <Path Data="@logo:Lid@" Fill="{DynamicResource Logo2}"/>
          <Path Data="@logo:Body@" Fill="{DynamicResource Logo}"/>
        </Canvas>
      </Viewbox>
      <TextBlock x:Uid="fixed" DockPanel.Dock="Left" Text="Toolbox" FontWeight="SemiBold" VerticalAlignment="Center"/>
      <Button x:Name="BtnWindowClose" DockPanel.Dock="Right" Style="{StaticResource CaptionClose}"
              AutomationProperties.Name="Close">
        <Path Data="M0,0 L10,10 M10,0 L0,10" Width="10" Height="10"
              Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1"/>
      </Button>
      <Button x:Name="BtnMaximize" DockPanel.Dock="Right" Style="{StaticResource Caption}"
              AutomationProperties.Name="Maximize">
        <Path x:Name="MaximizeGlyph" Data="M0.5,0.5 H9.5 V9.5 H0.5 Z" Width="10" Height="10"
              Stroke="{DynamicResource Fg}" StrokeThickness="1"/>
      </Button>
      <Button x:Name="BtnMinimize" DockPanel.Dock="Right" Style="{StaticResource Caption}"
              AutomationProperties.Name="Minimize">
        <Path Data="M0,5.5 H10" Width="10" Height="10" Stroke="{DynamicResource Fg}" StrokeThickness="1"/>
      </Button>
    </DockPanel>
    <!-- Between the name and the buttons, in the middle of the window. The window can be dragged beside it. -->
    <Button x:Name="BtnFind" Grid.Row="0" Style="{StaticResource FindButton}" Margin="170,0" MaxWidth="420"
            AutomationProperties.Name="Search everywhere" AutomationProperties.AcceleratorKey="Ctrl+K">
      <DockPanel>
        <Viewbox DockPanel.Dock="Left" Width="16" Height="16" Margin="0,0,10,0"><Canvas Width="20" Height="20"><Path Data="@search@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
        <TextBlock x:Uid="fixed" DockPanel.Dock="Right" Text="Ctrl+K" FontSize="12" Foreground="{DynamicResource Muted}" Margin="10,0,0,0" VerticalAlignment="Center"/>
        <TextBlock Text="Search everywhere" FontSize="14" Foreground="{DynamicResource Muted}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
      </DockPanel>
    </Button>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition x:Name="NavColumn" Width="232"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- ============ sidebar ============ -->
      <DockPanel Grid.Column="0" Margin="8,6,8,12">
        <StackPanel DockPanel.Dock="Bottom">
          <DockPanel x:Name="FootCatalog" Height="28" Background="Transparent">
            <Viewbox DockPanel.Dock="Left" Width="16" Height="16" Margin="12,0,13,0">
              <Canvas Width="20" Height="20"><Path x:Name="FootCatalogIcon" Data="@plug-connected@" Fill="{DynamicResource Ok}"/></Canvas>
            </Viewbox>
            <TextBlock x:Name="FootCatalogText" FontSize="12" Foreground="{DynamicResource Muted}" VerticalAlignment="Center"/>
          </DockPanel>
          <DockPanel x:Name="FootAdmin" Height="28" Background="Transparent">
            <Viewbox DockPanel.Dock="Left" Width="16" Height="16" Margin="12,0,13,0">
              <Canvas Width="20" Height="20"><Path Data="@shield-checkmark@" Fill="{DynamicResource Muted}"/></Canvas>
            </Viewbox>
            <TextBlock x:Name="FootAdminText" FontSize="12" Foreground="{DynamicResource Muted}" VerticalAlignment="Center"/>
          </DockPanel>
        </StackPanel>
        <ScrollViewer VerticalScrollBarVisibility="Hidden" Focusable="False">
          <StackPanel>
            <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" AutomationProperties.Name="Overview">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@home@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavHomeText" Text="Overview" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavApps" Style="{StaticResource Nav}" AutomationProperties.Name="Apps">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@apps@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavAppsText" Text="Apps" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavUpdates" Style="{StaticResource Nav}" HorizontalContentAlignment="Stretch" AutomationProperties.Name="Updates">
              <DockPanel LastChildFill="False">
                <Viewbox Width="18" Height="18"><Canvas Width="20" Height="20"><Path Data="@arrow-sync@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavUpdatesText" Text="Updates" VerticalAlignment="Center" Margin="13,0,0,0"/>
                <TextBlock x:Name="NavUpdatesBadge" x:Uid="fixed" DockPanel.Dock="Right" FontSize="12" FontWeight="SemiBold"
                           Foreground="{DynamicResource Amber}" VerticalAlignment="Center" Margin="0,0,6,0" Visibility="Collapsed"/>
              </DockPanel>
            </RadioButton>
            <RadioButton x:Name="NavTweaks" Style="{StaticResource Nav}" AutomationProperties.Name="System tweaks">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@options@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavTweaksText" Text="System tweaks" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavScripts" Style="{StaticResource Nav}" AutomationProperties.Name="Scripts">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@window-console@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavScriptsText" Text="Scripts" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <Rectangle Height="1" Margin="6,6,6,8" Fill="{DynamicResource Line}"/>
            <RadioButton x:Name="NavPresets" Style="{StaticResource Nav}" AutomationProperties.Name="Presets">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@box-multiple@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavPresetsText" Text="Presets" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}" AutomationProperties.Name="History">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@history@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavHistoryText" Text="History" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavBackups" Style="{StaticResource Nav}" AutomationProperties.Name="Backups">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@archive@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavBackupsText" Text="Backups" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
            <Rectangle Height="1" Margin="6,6,6,8" Fill="{DynamicResource Line}"/>
            <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" AutomationProperties.Name="Settings">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@settings@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavSettingsText" Text="Settings" VerticalAlignment="Center"/>
              </StackPanel>
            </RadioButton>
          </StackPanel>
        </ScrollViewer>
      </DockPanel>

      <!-- ============ content ============ -->
      <Border x:Name="PageArea" Grid.Column="1" Background="{DynamicResource Bg}" BorderBrush="{DynamicResource Line}"
              BorderThickness="1,1,0,0" CornerRadius="8,0,0,0">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <!-- ============ connection banner, 89-Offline.ps1 ============ -->
          <StackPanel Grid.Row="0">
          <Border x:Name="OfflineBox" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="0,0,0,1"
                  CornerRadius="7,0,0,0" Padding="28,10" Visibility="Collapsed">
            <DockPanel>
              <Button x:Name="BtnOfflineRetry" DockPanel.Dock="Right" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="16,0,0,0"
                      VerticalAlignment="Center" AutomationProperties.Name="Try again">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@arrow-clockwise@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                  <TextBlock Text="Try again" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <Viewbox DockPanel.Dock="Left" Width="18" Height="18" Margin="0,0,12,0">
                <Canvas Width="20" Height="20"><Path x:Name="OfflineIcon" Fill="{DynamicResource Amber}"/></Canvas>
              </Viewbox>
              <TextBlock x:Name="OfflineText" x:Uid="fixed" TextWrapping="Wrap" VerticalAlignment="Center"/>
            </DockPanel>
          </Border>
          <DockPanel x:Name="PageHead" Margin="28,22,28,16">
            <Grid x:Name="SearchArea" DockPanel.Dock="Right" Width="250" VerticalAlignment="Bottom" Margin="16,0,0,0">
              <TextBox x:Name="SearchBox" Padding="32,0,8,0" AutomationProperties.Name="Search this list (Ctrl+F)">
                <TextBox.ContextMenu>
                  <ContextMenu>
                    <MenuItem Command="ApplicationCommands.Cut" Header="Cut"/>
                    <MenuItem Command="ApplicationCommands.Copy" Header="Copy"/>
                    <MenuItem Command="ApplicationCommands.Paste" Header="Paste"/>
                    <MenuItem Command="ApplicationCommands.SelectAll" Header="Select all"/>
                  </ContextMenu>
                </TextBox.ContextMenu>
              </TextBox>
              <Viewbox Width="15" Height="15" HorizontalAlignment="Left" Margin="11,0,0,0" IsHitTestVisible="False">
                <Canvas Width="20" Height="20"><Path Data="@search@" Fill="{DynamicResource Muted}"/></Canvas>
              </Viewbox>
              <TextBlock x:Name="SearchHint" Text="Search this list (Ctrl+F)" FontSize="13" Foreground="{DynamicResource Muted}"
                         Margin="34,0,6,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
            </Grid>
            <Button x:Name="BtnStop" x:Uid="fixed" DockPanel.Dock="Right" Style="{StaticResource Btn}" FontWeight="SemiBold"
                    Margin="16,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
            <Button x:Name="BtnHomeRefresh" DockPanel.Dock="Right" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="16,0,0,0"
                    VerticalAlignment="Bottom" Visibility="Collapsed" AutomationProperties.Name="Refresh">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@arrow-clockwise@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                <TextBlock Text="Refresh" VerticalAlignment="Center"/>
              </StackPanel>
            </Button>
            <StackPanel x:Name="BackupHead" DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Bottom" Visibility="Collapsed">
              <Button x:Name="BtnAddPoint" x:Uid="fixed" Style="{StaticResource BtnAdd}" FontWeight="SemiBold"/>
              <Button x:Name="BtnAddDrivers" x:Uid="fixed" Style="{StaticResource BtnAdd}" FontWeight="SemiBold"/>
              <Button x:Name="BtnAddList" x:Uid="fixed" Style="{StaticResource BtnAdd}" FontWeight="SemiBold" Margin="0"/>
            </StackPanel>
            <StackPanel x:Name="PresetHead" DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Bottom" Visibility="Collapsed">
              <Button x:Name="BtnPresetImport" Style="{StaticResource Btn}" FontWeight="SemiBold" ToolTip="A saved list opens as a new preset. Nothing is run." AutomationProperties.Name="Import">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@save@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                  <TextBlock Text="Import" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <Button x:Name="BtnPresetPc" Style="{StaticResource Btn}" FontWeight="SemiBold" ToolTipService.ShowOnDisabled="True" AutomationProperties.Name="Create from this PC">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@desktop@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                  <TextBlock Text="Create from this PC" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <Button x:Name="BtnPresetNew" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0" AutomationProperties.Name="New">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@add@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                  <TextBlock Text="New" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
            </StackPanel>
            <StackPanel>
              <TextBlock x:Name="PageTitle" FontSize="26" FontWeight="SemiBold"/>
              <TextBlock x:Name="PageSub" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          </StackPanel>
'@

$XamlPages = @'
          <TabControl x:Name="Tabs" Grid.Row="1" Style="{StaticResource Pages}">
            <TabItem x:Name="AppsTab" x:Uid="fixed" Header="apps" Focusable="False" AutomationProperties.Name="Apps">
              <DockPanel x:Name="AppsView">
                <DockPanel DockPanel.Dock="Top" Margin="28,0,28,8">
                  <ComboBox x:Name="CategoryBox" DockPanel.Dock="Right" MinWidth="160" VerticalAlignment="Top"
                            AutomationProperties.Name="Category"/>
                  <WrapPanel x:Name="AppChips">
                    <RadioButton x:Name="ChipAll" Tag="all" GroupName="appchips" Style="{StaticResource Chip}" Content="All" IsChecked="True"/>
                    <RadioButton x:Name="ChipInstalled" Tag="installed" GroupName="appchips" Style="{StaticResource Chip}" Content="Installed"/>
                    <RadioButton x:Name="ChipMissing" Tag="missing" GroupName="appchips" Style="{StaticResource Chip}" Content="Not installed"/>
                    <RadioButton x:Name="ChipFavourites" Tag="favourites" GroupName="appchips" Style="{StaticResource Chip}" Content="Favourites"/>
                    <RadioButton x:Name="ChipPreinstalled" Tag="preinstalled" GroupName="appchips" Style="{StaticResource Chip}" Content="Preinstalled"/>
                    <RadioButton x:Name="ChipSelected" x:Uid="fixed" Tag="selected" GroupName="appchips"
                                 Style="{StaticResource Chip}" Visibility="Collapsed"/>
                  </WrapPanel>
                </DockPanel>
                <DockPanel DockPanel.Dock="Top" Margin="28,0,28,8" MinHeight="34">
                  <Button x:Name="BtnLists" DockPanel.Dock="Right" Content="Presets and lists" Style="{StaticResource Btn}"
                          Margin="8,0,0,0" VerticalAlignment="Top"/>
                  <WrapPanel VerticalAlignment="Center">
                    <TextBlock x:Name="AppsCount" VerticalAlignment="Center" Margin="0,0,10,0" MinHeight="18"
                               Foreground="{DynamicResource Muted}"/>
                    <Button x:Name="BtnInstall" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                    <Button x:Name="BtnUpdate" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                    <Button x:Name="BtnUninstall" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                    <Button x:Name="BtnUpdateAll" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                    <Button x:Name="BtnAppsNone" Content="Clear selection" Style="{StaticResource Btn}"/>
                  </WrapPanel>
                </DockPanel>
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <DockPanel>
                    <Border DockPanel.Dock="Top" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,1">
                      <Grid x:Name="AppHead" Margin="0,0,12,0">
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="60"/><ColumnDefinition Width="*"/><ColumnDefinition Width="128"/>
                        <ColumnDefinition Width="128"/><ColumnDefinition Width="150"/><ColumnDefinition Width="138"/>
                      </Grid.ColumnDefinitions>
                        <CheckBox x:Name="AppsAll" Margin="28,0,0,0" HorizontalAlignment="Left" VerticalAlignment="Center"
                                  AutomationProperties.Name="Select all shown" ToolTip="Select all shown"/>
                        <Button x:Name="SortName" Grid.Column="1" Style="{StaticResource HeadButton}">
                        <StackPanel Orientation="Horizontal">
                          <TextBlock Text="App"/>
                          <Path Data="M 0,0 L 4,4 L 8,0" Stroke="{DynamicResource Muted}" StrokeThickness="1.2" Width="9" Height="5"
                                Margin="6,2,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                        <Button x:Name="SortVersion" Grid.Column="2" Style="{StaticResource HeadButton}">
                        <StackPanel Orientation="Horizontal">
                          <TextBlock Text="Version"/>
                          <Path Data="M 0,0 L 4,4 L 8,0" Stroke="{DynamicResource Muted}" StrokeThickness="1.2" Width="9" Height="5"
                                Margin="6,2,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                        <Button x:Name="SortAvailable" Grid.Column="3" Style="{StaticResource HeadButton}">
                        <StackPanel Orientation="Horizontal">
                          <TextBlock Text="Available"/>
                          <Path Data="M 0,0 L 4,4 L 8,0" Stroke="{DynamicResource Muted}" StrokeThickness="1.2" Width="9" Height="5"
                                Margin="6,2,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                        <Button x:Name="SortState" Grid.Column="4" Style="{StaticResource HeadButton}">
                        <StackPanel Orientation="Horizontal">
                          <TextBlock Text="State"/>
                          <Path Data="M 0,0 L 4,4 L 8,0" Stroke="{DynamicResource Muted}" StrokeThickness="1.2" Width="9" Height="5"
                                Margin="6,2,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                      </Grid>
                    </Border>
                    <Grid>
                      <ScrollViewer VerticalScrollBarVisibility="Visible" Focusable="False">
                        <StackPanel x:Name="AppsPanel"/>
                      </ScrollViewer>
                      <TextBlock x:Name="AppsEmpty" Margin="28,20" VerticalAlignment="Top" TextWrapping="Wrap"
                                 Foreground="{DynamicResource Muted}" Visibility="Collapsed"/>
                    </Grid>
                  </DockPanel>
                  <Border x:Name="DetailPane" Grid.Column="1" Width="330" Visibility="Collapsed"
                          Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="1,1,0,0">
                    <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                      <StackPanel x:Name="DetailPanel" Margin="22,20,16,16"/>
                    </ScrollViewer>
                  </Border>
                </Grid>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="tweaks" Focusable="False" AutomationProperties.Name="System tweaks">
              <DockPanel>
                <WrapPanel DockPanel.Dock="Top" Margin="28,0,28,8">
                  <RadioButton x:Name="ChipTweakAll" Tag="all" GroupName="tweakchips" Style="{StaticResource Chip}" Content="All" IsChecked="True"/>
                  <RadioButton x:Name="ChipTweakActive" Tag="active" GroupName="tweakchips" Style="{StaticResource Chip}" Content="Active"/>
                  <RadioButton x:Name="ChipTweakLow" Tag="low" GroupName="tweakchips" Style="{StaticResource Chip}" Content="Low risk"/>
                  <RadioButton x:Name="ChipTweakAdvanced" Tag="advanced" GroupName="tweakchips" Style="{StaticResource Chip}" Content="Advanced"/>
                  <RadioButton x:Name="ChipTweakHigh" Tag="high" GroupName="tweakchips" Style="{StaticResource Chip}" Content="High risk"/>
                </WrapPanel>
                <WrapPanel DockPanel.Dock="Top" Margin="28,0,28,0" MinHeight="34">
                  <TextBlock x:Name="TweaksCount" VerticalAlignment="Center" Margin="0,0,10,0"
                             Foreground="{DynamicResource Muted}"/>
                  <Button x:Name="BtnTweakApply" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                  <Button x:Name="BtnTweakUndo" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                  <Button x:Name="BtnTweaksNone" Content="Clear selection" Style="{StaticResource Btn}"/>
                </WrapPanel>
                <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                  <StackPanel Margin="28,0,16,16">
                    <StackPanel x:Name="TweaksPanel"/>
                    <TextBlock x:Name="TweaksEmpty" Margin="0,16,0,0" Foreground="{DynamicResource Muted}" Visibility="Collapsed"/>
                  </StackPanel>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="scripts" Focusable="False" AutomationProperties.Name="Scripts">
              <DockPanel>
                <WrapPanel DockPanel.Dock="Top" Margin="28,0,28,0" MinHeight="34">
                  <TextBlock x:Name="ScriptsCount" VerticalAlignment="Center" Margin="0,0,10,0"
                             Foreground="{DynamicResource Muted}"/>
                  <Button x:Name="BtnRunScripts" x:Uid="fixed" Style="{StaticResource BtnAdd}"/>
                  <Button x:Name="BtnScriptsNone" Content="Clear selection" Style="{StaticResource Btn}"/>
                </WrapPanel>
                <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                  <StackPanel Margin="28,0,16,16">
                    <StackPanel x:Name="ScriptsPanel"/>
                    <TextBlock x:Name="ScriptsEmpty" Margin="0,16,0,0" Foreground="{DynamicResource Muted}" Visibility="Collapsed"/>
                  </StackPanel>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="history" Focusable="False" AutomationProperties.Name="History">
              <Grid>
                <ScrollViewer x:Name="HistoryScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                              FocusVisualStyle="{x:Null}">
                  <StackPanel Margin="28,0,16,16">
                    <Border x:Name="HistoryCard" Style="{StaticResource CardBox}" Margin="0,0,0,14" Visibility="Collapsed">
                      <StackPanel x:Name="HistoryList"/>
                    </Border>
                    <TextBlock x:Name="HistoryNote" x:Uid="fixed" Foreground="{DynamicResource Muted}" Margin="0,0,0,14"/>
                    <Button x:Name="BtnHistoryOlder" Content="Show older" Style="{StaticResource Btn}" HorizontalAlignment="Left"
                            Visibility="Collapsed"/>
                  </StackPanel>
                </ScrollViewer>
                <StackPanel x:Name="HistoryEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="28,0,28,60"
                            Visibility="Collapsed">
                  <Viewbox Width="44" Height="44"><Canvas Width="20" Height="20"><Path Data="@history@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                  <TextBlock Text="You have not run anything yet" FontSize="20" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,16,0,6"/>
                  <TextBlock Text="After the first plan you will find here what changed, what failed and what can be undone." MaxWidth="460"
                             TextWrapping="Wrap" TextAlignment="Center" Foreground="{DynamicResource Muted}"/>
                  <Button x:Name="BtnHistoryPresets" Style="{StaticResource BtnPrimary}" Margin="0,20,0,0" HorizontalAlignment="Center"
                          AutomationProperties.Name="Set up this PC">
                    <StackPanel Orientation="Horizontal">
                      <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@desktop@" Fill="{DynamicResource OnBtn}"/></Canvas></Viewbox>
                      <TextBlock Text="Set up this PC" VerticalAlignment="Center"/>
                    </StackPanel>
                  </Button>
                </StackPanel>
              </Grid>
            </TabItem>

            <TabItem x:Uid="fixed" Header="settings" Focusable="False" AutomationProperties.Name="Settings">
              <ScrollViewer x:Name="SettingsScroll" VerticalScrollBarVisibility="Auto" Focusable="False">
                <Grid Margin="28,0,28,8">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*" MaxWidth="860"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel>
                    <TextBlock Text="General" Style="{StaticResource GroupTitle}"/>
                    <Border Style="{StaticResource CardBox}">
                      <StackPanel>
                        <Border Style="{StaticResource FirstRow}">
                          <DockPanel>
                            <ComboBox x:Name="SetTheme" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Theme">
                              <ComboBoxItem Tag="system" Content="Same as Windows"/>
                              <ComboBoxItem Tag="dark" Content="Dark"/>
                              <ComboBoxItem Tag="light" Content="Light"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Theme" FontWeight="SemiBold"/>
                              <TextBlock Text="Window colours" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ComboBox x:Name="SetLanguage" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Language">
                              <ComboBoxItem Tag="system" Content="Same as Windows"/>
                              <ComboBoxItem x:Uid="fixed" Tag="sk" Content="Sloven&#x10D;ina"/>
                              <ComboBoxItem x:Uid="fixed" Tag="en" Content="English"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Language" FontWeight="SemiBold"/>
                              <TextBlock Text="Changes at once, no restart" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ComboBox x:Name="SetStart" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Start screen">
                              <ComboBoxItem Tag="home" Content="Overview"/>
                              <ComboBoxItem Tag="apps" Content="Apps"/>
                              <ComboBoxItem Tag="updates" Content="Updates"/>
                              <ComboBoxItem Tag="tweaks" Content="System tweaks"/>
                              <ComboBoxItem Tag="scripts" Content="Scripts"/>
                              <ComboBoxItem Tag="presets" Content="Presets"/>
                              <ComboBoxItem Tag="history" Content="History"/>
                              <ComboBoxItem Tag="backups" Content="Backups"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Start screen" FontWeight="SemiBold"/>
                              <TextBlock Text="What opens first" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ToggleButton x:Name="SetCompact" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Compact lists"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Compact lists" FontWeight="SemiBold"/>
                              <TextBlock Text="Shorter rows without descriptions" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                      </StackPanel>
                    </Border>

                    <TextBlock Text="Installs" Style="{StaticResource GroupTitle}"/>
                    <Border Style="{StaticResource CardBox}">
                      <StackPanel>
                        <Border Style="{StaticResource FirstRow}">
                          <DockPanel>
                            <ComboBox x:Name="SetManager" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Preferred package manager">
                              <ComboBoxItem x:Uid="fixed" Tag="winget" Content="winget"/>
                              <ComboBoxItem x:Uid="fixed" Tag="choco" Content="Chocolatey"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Preferred package manager" FontWeight="SemiBold"/>
                              <TextBlock Text="The other one is used when the first fails. Updates always go through winget." Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ToggleButton x:Name="SetNeeds" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Add dependencies"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Add dependencies" FontWeight="SemiBold"/>
                              <TextBlock Text="SSHFS-Win for example adds WinFsp. Otherwise the plan only shows what is missing." Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ToggleButton x:Name="SetSkip" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Skip installed apps"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Skip installed apps" FontWeight="SemiBold"/>
                              <TextBlock Text="In presets and lists. Otherwise they are installed again." Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ComboBox x:Name="SetRetries" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Retry after a failure">
                              <ComboBoxItem Tag="0" Content="Do not retry"/>
                              <ComboBoxItem Tag="1" Content="1 retry"/>
                              <ComboBoxItem Tag="2" Content="2 retries"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Retry after a failure" FontWeight="SemiBold"/>
                              <TextBlock Text="Helps when the network drops or another installation is running" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                      </StackPanel>
                    </Border>

                    <TextBlock Text="Safety and backups" Style="{StaticResource GroupTitle}"/>
                    <Border Style="{StaticResource CardBox}">
                      <StackPanel>
                        <Border Style="{StaticResource FirstRow}">
                          <DockPanel>
                            <ToggleButton x:Name="SetPoint" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Restore point before a plan"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Restore point before a plan" FontWeight="SemiBold"/>
                              <TextBlock Text="Can be turned off for a single plan" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ToggleButton x:Name="SetRisk" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Confirm higher risk"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Confirm higher risk" FontWeight="SemiBold"/>
                              <TextBlock Text="The plan does not start without it" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ComboBox x:Name="SetKeep" DockPanel.Dock="Right" Width="190" AutomationProperties.Name="Keep history">
                              <ComboBoxItem Tag="all" Content="Forever"/>
                              <ComboBoxItem Tag="365" Content="1 year"/>
                              <ComboBoxItem Tag="90" Content="90 days"/>
                            </ComboBox>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Keep history" FontWeight="SemiBold"/>
                              <TextBlock Text="Records with tweaks that can still be restored always stay" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <Button x:Name="BtnOpenBackups" DockPanel.Dock="Right" Style="{StaticResource Btn}" Margin="0"
                                    VerticalAlignment="Center" AutomationProperties.Name="Open Backups">
                              <StackPanel Orientation="Horizontal">
                                <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@archive@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                                <TextBlock Text="Open Backups" VerticalAlignment="Center"/>
                              </StackPanel>
                            </Button>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Backups" FontWeight="SemiBold"/>
                              <TextBlock Text="Everything you can go back to" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                      </StackPanel>
                    </Border>

                    <TextBlock Text="Advanced" Style="{StaticResource GroupTitle}"/>
                    <Border Style="{StaticResource CardBox}">
                      <StackPanel>
                        <Border Style="{StaticResource FirstRow}">
                          <DockPanel>
                            <Button x:Name="BtnCheckCatalog" DockPanel.Dock="Right" Style="{StaticResource Btn}" Margin="0"
                                    VerticalAlignment="Center" AutomationProperties.Name="Check connection">
                              <StackPanel Orientation="Horizontal">
                                <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@arrow-clockwise@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                                <TextBlock Text="Check connection" VerticalAlignment="Center"/>
                              </StackPanel>
                            </Button>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Catalog source" FontWeight="SemiBold"/>
                              <TextBlock x:Name="CatalogSource" Style="{StaticResource RowSub}"/>
                              <TextBlock x:Name="CatalogResult" Style="{StaticResource RowSub}" Visibility="Collapsed"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <ToggleButton x:Name="SetDiagnostic" DockPanel.Dock="Right" Style="{StaticResource Switch}"
                                          AutomationProperties.Name="Diagnostic mode"/>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Diagnostic mode" FontWeight="SemiBold"/>
                              <TextBlock Text="A more detailed log of every step" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <DockPanel>
                            <Button x:Name="BtnOpenLogs" DockPanel.Dock="Right" Style="{StaticResource Btn}" Margin="0"
                                    VerticalAlignment="Center" AutomationProperties.Name="Open folder">
                              <StackPanel Orientation="Horizontal">
                                <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@folder-open@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                                <TextBlock Text="Open folder" VerticalAlignment="Center"/>
                              </StackPanel>
                            </Button>
                            <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                              <TextBlock Text="Logs" FontWeight="SemiBold"/>
                              <TextBlock x:Name="LogPath" Style="{StaticResource RowSub}"/>
                            </StackPanel>
                          </DockPanel>
                        </Border>
                        <Border Style="{StaticResource Row}">
                          <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="AboutName" FontWeight="SemiBold"/>
                            <TextBlock x:Name="AboutBuilt" Style="{StaticResource RowSub}"/>
                          </StackPanel>
                        </Border>
                      </StackPanel>
                    </Border>
                  </StackPanel>
                </Grid>
              </ScrollViewer>
            </TabItem>

            <TabItem x:Name="UpdatesTab" x:Uid="fixed" Header="updates" Focusable="False" AutomationProperties.Name="Updates"/>

            <TabItem x:Uid="fixed" Header="plan" Focusable="False" AutomationProperties.Name="Change plan">
              <DockPanel>
                <TextBlock x:Name="PlanNoteText" x:Uid="fixed" DockPanel.Dock="Top" Margin="28,0,28,12" TextWrapping="Wrap"
                           Foreground="{DynamicResource Muted}" Visibility="Collapsed"/>
                <Grid>
                  <ScrollViewer x:Name="PlanScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                                FocusVisualStyle="{x:Null}">
                    <StackPanel Margin="28,0,16,6">
                      <Border x:Name="FailBox" Style="{StaticResource CardBox}" BorderBrush="{DynamicResource Amber}"
                              Padding="22,20" Margin="0,0,0,16" Visibility="Collapsed">
                        <DockPanel>
                          <Viewbox DockPanel.Dock="Left" Width="26" Height="26" Margin="0,0,16,0" VerticalAlignment="Top">
                            <Canvas Width="20" Height="20"><Path Data="@warning@" Fill="{DynamicResource Amber}"/></Canvas>
                          </Viewbox>
                          <StackPanel>
                            <TextBlock x:Name="PlanFailTitle" x:Uid="fixed" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
                            <TextBlock TextWrapping="Wrap" MaxWidth="640" HorizontalAlignment="Left" Margin="0,6,0,6"
                                       Text="The previous state of tweaks is saved to History even without it. Without a restore point you cannot undo scripts and some removed apps."/>
                            <TextBlock x:Name="PlanFailDetail" x:Uid="fixed" Style="{StaticResource RowSub}"/>
                            <WrapPanel Margin="0,8,0,-8">
                              <Button x:Name="BtnPointRetry" Content="Try again" Style="{StaticResource BtnPrimary}" Margin="0,0,8,8"/>
                              <Button x:Name="BtnPointSkip" Content="Continue without it" Style="{StaticResource Btn}" Margin="0,0,8,8"/>
                              <Button x:Name="BtnPointCancel" Content="Cancel" Style="{StaticResource Btn}" Margin="0,0,8,8"/>
                            </WrapPanel>
                          </StackPanel>
                        </DockPanel>
                      </Border>
                      <!-- Set-PlanLayout moves the check beside the groups or above them. -->
                      <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                        <Border x:Name="PlanSide" Style="{StaticResource CardBox}" Padding="18,14,18,16" Margin="0,0,0,14"
                                VerticalAlignment="Top">
                          <StackPanel>
                            <TextBlock Text="Plan check" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <StackPanel x:Name="PlanChecks"/>
                            <Rectangle Height="1" Margin="0,16,0,14" Fill="{DynamicResource Line}"/>
                            <CheckBox x:Name="BoxPoint" Content="Create a restore point first" FontWeight="SemiBold"/>
                            <TextBlock x:Name="BoxPointText" x:Uid="fixed" Style="{StaticResource RowSub}" Margin="28,0,0,0"/>
                            <StackPanel x:Name="RiskArea" Margin="0,10,0,0">
                              <CheckBox x:Name="BoxRisk" Content="I accept the higher risk" FontWeight="SemiBold"/>
                              <TextBlock x:Name="BoxRiskText" x:Uid="fixed" Style="{StaticResource RowSub}" Margin="28,0,0,0"/>
                            </StackPanel>
                          </StackPanel>
                        </Border>
                        <StackPanel x:Name="PlanGroups" Grid.Row="1"/>
                      </Grid>
                    </StackPanel>
                  </ScrollViewer>
                  <StackPanel x:Name="PlanEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="28,0,28,60">
                    <Viewbox Width="44" Height="44"><Canvas Width="20" Height="20"><Path Data="@document-text@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                    <TextBlock Text="The plan is empty" FontSize="20" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,16,0,6"/>
                    <TextBlock Text="Add apps, tweaks or a whole preset. Nothing changes until you run the plan." MaxWidth="460"
                               TextWrapping="Wrap" TextAlignment="Center" Foreground="{DynamicResource Muted}"/>
                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,20,0,0">
                      <Button x:Name="BtnPlanPreset" Style="{StaticResource BtnPrimary}" AutomationProperties.Name="Choose a preset">
                        <StackPanel Orientation="Horizontal">
                          <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@box-multiple@" Fill="{DynamicResource OnBtn}"/></Canvas></Viewbox>
                          <TextBlock Text="Choose a preset" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                      <Button x:Name="BtnPlanApps" Style="{StaticResource Btn}" Margin="0" AutomationProperties.Name="Browse apps">
                        <StackPanel Orientation="Horizontal">
                          <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@apps@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                          <TextBlock Text="Browse apps" VerticalAlignment="Center" FontWeight="SemiBold"/>
                        </StackPanel>
                      </Button>
                    </StackPanel>
                  </StackPanel>
                </Grid>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="run" Focusable="False" AutomationProperties.Name="Progress">
              <DockPanel>
                <ProgressBar x:Name="RunBar" DockPanel.Dock="Top" Height="6" Margin="28,0,28,16" Minimum="0" Maximum="100"
                             AutomationProperties.Name="Progress"/>
                <ScrollViewer x:Name="RunScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                              FocusVisualStyle="{x:Null}" AutomationProperties.Name="Progress">
                  <StackPanel Margin="28,0,16,4">
                    <TextBlock x:Name="RunWait" x:Uid="fixed" TextWrapping="Wrap" Foreground="{DynamicResource Muted}"/>
                    <Border x:Name="RunCard" Style="{StaticResource CardBox}" Padding="24,20,24,16" Margin="0,0,0,16" Visibility="Collapsed"/>
                    <Border x:Name="RunListBox" Style="{StaticResource CardBox}" Margin="0,0,0,16">
                      <StackPanel x:Name="RunList"/>
                    </Border>
                  </StackPanel>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="backups" Focusable="False" AutomationProperties.Name="Backups">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <ScrollViewer x:Name="BackupScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                              FocusVisualStyle="{x:Null}">
                  <StackPanel Margin="28,0,16,0">
                    <Border x:Name="BackupErrorBox" Style="{StaticResource CardBox}" BorderBrush="{DynamicResource Amber}" Padding="18,12"
                            Visibility="Collapsed">
                      <DockPanel>
                        <Viewbox DockPanel.Dock="Left" Width="20" Height="20" Margin="0,0,14,0" VerticalAlignment="Top">
                          <Canvas Width="20" Height="20"><Path Data="@warning@" Fill="{DynamicResource Amber}"/></Canvas>
                        </Viewbox>
                        <TextBlock x:Name="BackupErrorText" x:Uid="fixed" TextWrapping="Wrap"/>
                      </DockPanel>
                    </Border>
                    <TextBlock Text="State of tweaks" Style="{StaticResource GroupTitle}" Margin="0"/>
                    <TextBlock Text="Toolbox saves it before every change." Style="{StaticResource RowSub}" Margin="0,2,0,8"/>
                    <Border Style="{StaticResource CardBox}" Margin="0,0,0,8"><StackPanel x:Name="BackupTweaks"/></Border>
                    <Button x:Name="BtnBackupOlder" Content="Show older" Style="{StaticResource Btn}" HorizontalAlignment="Left"
                            Margin="0,4,0,8" Visibility="Collapsed"/>
                    <DockPanel Margin="0,10,0,8">
                      <Button x:Name="BtnSystemRestore" DockPanel.Dock="Right" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="16,0,0,0"
                              VerticalAlignment="Center" AutomationProperties.Name="Open System Restore of Windows" Visibility="Collapsed">
                        <StackPanel Orientation="Horizontal">
                          <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@arrow-undo@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                          <TextBlock Text="Open System Restore" VerticalAlignment="Center"/>
                        </StackPanel>
                      </Button>
                      <StackPanel>
                        <TextBlock Text="Windows restore points" Style="{StaticResource GroupTitle}" Margin="0"/>
                        <TextBlock Text="They bring back the whole system, not only the changes of Toolbox. Windows does it and restarts the PC."
                                   Style="{StaticResource RowSub}" Margin="0,2,0,0"/>
                      </StackPanel>
                    </DockPanel>
                    <Border Style="{StaticResource CardBox}" Margin="0,0,0,18"><StackPanel x:Name="BackupPoints"/></Border>
                    <TextBlock Text="Saved files" Style="{StaticResource GroupTitle}" Margin="0"/>
                    <TextBlock Text="Copy them off this PC before you reinstall Windows." Style="{StaticResource RowSub}" Margin="0,2,0,8"/>
                    <Border Style="{StaticResource CardBox}"><StackPanel x:Name="BackupFiles"/></Border>
                  </StackPanel>
                </ScrollViewer>
                <Border x:Name="BackupPane" Grid.Column="1" Width="330" HorizontalAlignment="Right" Visibility="Collapsed"
                        Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="1,1,0,0">
                  <DockPanel>
                    <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="22,14,16,14">
                      <Button x:Name="BtnBackupRestore" x:Uid="fixed" Style="{StaticResource BtnPrimary}" Height="38" Margin="0"/>
                    </Border>
                    <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                      <StackPanel x:Name="BackupPanel" Margin="22,20,16,16"/>
                    </ScrollViewer>
                  </DockPanel>
                </Border>
              </Grid>
            </TabItem>

            <TabItem x:Uid="fixed" Header="presets" Focusable="False" AutomationProperties.Name="Presets">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <ScrollViewer x:Name="PresetScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                              FocusVisualStyle="{x:Null}">
                  <StackPanel Margin="28,0,2,4">
                    <Border x:Name="PresetErrorBox" Style="{StaticResource CardBox}" BorderBrush="{DynamicResource Amber}" Padding="18,12"
                            Margin="0,0,14,14" Visibility="Collapsed">
                      <DockPanel>
                        <Viewbox DockPanel.Dock="Left" Width="20" Height="20" Margin="0,0,14,0" VerticalAlignment="Top">
                          <Canvas Width="20" Height="20"><Path Data="@warning@" Fill="{DynamicResource Amber}"/></Canvas>
                        </Viewbox>
                        <TextBlock x:Name="PresetErrorText" x:Uid="fixed" TextWrapping="Wrap"/>
                      </DockPanel>
                    </Border>
                    <Grid x:Name="PresetGrid"/>
                  </StackPanel>
                </ScrollViewer>
                <StackPanel x:Name="PresetEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="28,0,28,60"
                            Visibility="Collapsed">
                  <Viewbox Width="44" Height="44"><Canvas Width="20" Height="20"><Path Data="@box-multiple@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
                  <TextBlock Text="There are no presets yet" FontSize="20" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,16,0,6"/>
                  <TextBlock Text="Make one from this PC, pick the items yourself, or import a saved list." MaxWidth="460"
                             TextWrapping="Wrap" TextAlignment="Center" Foreground="{DynamicResource Muted}"/>
                </StackPanel>
                <Border x:Name="PresetPane" Grid.Column="1" Width="330" HorizontalAlignment="Right" Visibility="Collapsed"
                        Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="1,1,0,0">
                  <DockPanel>
                    <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="22,14,22,16">
                      <StackPanel>
                        <TextBlock x:Name="PresetAddNote" x:Uid="fixed" Style="{StaticResource RowSub}" Margin="0,0,0,8"/>
                        <Button x:Name="BtnPresetAdd" Content="Add to plan" Style="{StaticResource BtnPrimary}" Height="38" Margin="0,0,0,8"/>
                        <UniformGrid x:Name="PresetMore" Rows="1" Margin="-3,0"/>
                      </StackPanel>
                    </Border>
                    <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                      <StackPanel x:Name="PresetPanel" Margin="22,18,16,12"/>
                    </ScrollViewer>
                  </DockPanel>
                </Border>
              </Grid>
            </TabItem>

            <TabItem x:Uid="fixed" Header="preset-edit" Focusable="False" AutomationProperties.Name="Presets">
              <Grid Margin="28,0,28,20">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="300"/></Grid.ColumnDefinitions>
                <DockPanel Margin="0,0,18,0">
                  <TextBlock DockPanel.Dock="Top" Text="Name" Style="{StaticResource RowSub}" Margin="0,0,0,5"/>
                  <Grid DockPanel.Dock="Top">
                    <TextBox x:Name="EditName" MaxLength="60" FontSize="14" Padding="10,0" AutomationProperties.Name="Name"/>
                    <TextBlock x:Name="EditNameHint" Text="For example Home PC" Foreground="{DynamicResource Muted}" Margin="13,0,6,0"
                               VerticalAlignment="Center" IsHitTestVisible="False"/>
                  </Grid>
                  <TextBlock x:Name="EditNameNote" DockPanel.Dock="Top" Text="Another preset already has this name." FontSize="13"
                             Foreground="{DynamicResource Amber}" TextWrapping="Wrap" Margin="0,5,0,0" Visibility="Collapsed"/>
                  <WrapPanel DockPanel.Dock="Top" Margin="0,8,0,8">
                    <RadioButton x:Name="EditTabApps" x:Uid="fixed" Tag="apps" GroupName="edittabs" Style="{StaticResource Chip}" Margin="0,6,6,0" IsChecked="True"/>
                    <RadioButton x:Name="EditTabTweaks" x:Uid="fixed" Tag="tweaks" GroupName="edittabs" Style="{StaticResource Chip}" Margin="0,6,6,0"/>
                    <RadioButton x:Name="EditTabScripts" x:Uid="fixed" Tag="scripts" GroupName="edittabs" Style="{StaticResource Chip}" Margin="0,6,6,0"/>
                    <Grid Width="176" Margin="0,6,0,0">
                      <TextBox x:Name="EditFilter" Height="34" Padding="30,0,8,0" AutomationProperties.Name="Filter (Ctrl+F)"/>
                      <Viewbox Width="14" Height="14" HorizontalAlignment="Left" Margin="11,0,0,0" IsHitTestVisible="False">
                        <Canvas Width="20" Height="20"><Path Data="@search@" Fill="{DynamicResource Muted}"/></Canvas>
                      </Viewbox>
                      <TextBlock x:Name="EditFilterHint" Text="Filter (Ctrl+F)" FontSize="13" Foreground="{DynamicResource Muted}"
                                 Margin="33,0,6,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                    </Grid>
                  </WrapPanel>
                  <Border Style="{StaticResource CardBox}" Margin="0">
                    <Grid>
                      <ScrollViewer x:Name="EditScroll" VerticalScrollBarVisibility="Auto" Focusable="False">
                        <StackPanel x:Name="EditRows"/>
                      </ScrollViewer>
                      <TextBlock x:Name="EditNone" x:Uid="fixed" Margin="18,14" VerticalAlignment="Top" TextWrapping="Wrap"
                                 Foreground="{DynamicResource Muted}" Visibility="Collapsed"/>
                    </Grid>
                  </Border>
                </DockPanel>
                <Border Grid.Column="1" Style="{StaticResource CardBox}" Margin="0">
                  <DockPanel>
                    <StackPanel DockPanel.Dock="Top" Margin="18,15,18,8">
                      <TextBlock Text="Contents" FontWeight="SemiBold"/>
                      <TextBlock x:Name="EditSum" x:Uid="fixed" Style="{StaticResource RowSub}"/>
                    </StackPanel>
                    <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="18,12,18,16">
                      <StackPanel>
                        <TextBlock Text="Saved on this PC. Use Export to take it to another." Style="{StaticResource RowSub}"/>
                        <TextBlock x:Name="EditReason" x:Uid="fixed" FontSize="13" TextWrapping="Wrap" Margin="0,6,0,0"/>
                        <Button x:Name="BtnEditSave" Style="{StaticResource BtnPrimary}" FontWeight="SemiBold" Height="36" Margin="0,10,0,8" AutomationProperties.Name="Save preset">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@save@" Fill="{DynamicResource OnBtn}"/></Canvas></Viewbox>
                  <TextBlock Text="Save preset" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
                        <Button x:Name="BtnEditCancel" Style="{StaticResource Btn}" FontWeight="SemiBold" Height="36" Margin="0" AutomationProperties.Name="Cancel">
                <StackPanel Orientation="Horizontal">
                  <Viewbox Width="14" Height="14" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@dismiss@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                  <TextBlock Text="Cancel" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
                      </StackPanel>
                    </Border>
                    <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                      <StackPanel x:Name="EditChosen" Margin="18,0,8,8"/>
                    </ScrollViewer>
                  </DockPanel>
                </Border>
              </Grid>
            </TabItem>

            <!-- ============ overview, 88-Overview.ps1 ============ -->
            <TabItem x:Uid="fixed" Header="home" Focusable="False" AutomationProperties.Name="Overview">
              <ScrollViewer x:Name="HomeScroll" VerticalScrollBarVisibility="Visible" Focusable="True" IsTabStop="False"
                            FocusVisualStyle="{x:Null}">
                <StackPanel x:Name="HomePanel" Margin="28,0,16,6">
                  <Border x:Name="HomeSetupBox" Style="{StaticResource CardBox}" Margin="0,0,0,18" Padding="26,22,26,16" Visibility="Collapsed">
                    <StackPanel>
                      <TextBlock Text="Set up this PC" FontSize="20" FontWeight="SemiBold"/>
                      <TextBlock Text="Pick a preset. You see every change before it runs and can drop any of them." TextWrapping="Wrap"
                                 Foreground="{DynamicResource Muted}" Margin="0,6,0,18"/>
                      <UniformGrid x:Name="HomeCards" Columns="4" Margin="0,0,-10,0"/>
                    </StackPanel>
                  </Border>
                  <Border x:Name="HomeLoadBox" Style="{StaticResource CardBox}" Margin="0,0,0,18" Padding="20,9,0,9">
                    <WrapPanel x:Name="HomeLoads"/>
                  </Border>
                  <Border x:Name="HomeNumbersBox" Style="{StaticResource CardBox}" Margin="0,0,0,18">
                    <UniformGrid x:Name="HomeNumbers" Rows="1"/>
                  </Border>
                  <WrapPanel x:Name="HomeQuick" Margin="0,0,-10,8"/>
                  <Grid x:Name="HomeGrid">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <Border x:Name="HomeAttentionBox" Style="{StaticResource CardBox}" Padding="12,14,12,8">
                      <StackPanel>
                        <TextBlock Text="Needs attention" FontWeight="SemiBold" Margin="8,0,8,4"/>
                        <StackPanel x:Name="HomeAttention"/>
                      </StackPanel>
                    </Border>
                    <Border x:Name="HomePcBox" Style="{StaticResource CardBox}" Padding="20,14,20,14">
                      <StackPanel>
                        <TextBlock Text="This PC" FontWeight="SemiBold" Margin="0,0,0,6"/>
                        <StackPanel x:Name="HomePc"/>
                      </StackPanel>
                    </Border>
                  </Grid>
                  <Border x:Name="HomeRecentBox" Style="{StaticResource CardBox}" Margin="0,0,0,18" Padding="12,14,12,8">
                    <StackPanel>
                      <DockPanel Margin="8,0,8,4">
                        <Button x:Name="BtnHomeHistory" DockPanel.Dock="Right" Style="{StaticResource LinkButton}" Tag="page|history" AutomationProperties.Name="Show all operations">
                          <TextBlock Text="Show all" Foreground="{DynamicResource Acc}"/>
                        </Button>
                        <TextBlock Text="Recent operations" FontWeight="SemiBold"/>
                      </DockPanel>
                      <StackPanel x:Name="HomeRecent"/>
                    </StackPanel>
                  </Border>
                </StackPanel>
              </ScrollViewer>
            </TabItem>
          </TabControl>
'@

$XamlFoot = @'
          <!-- ============ no catalog: instead of the pages that need one ============ -->
          <Border x:Name="NoCatalogBox" Grid.Row="1" Background="{DynamicResource Bg}" CornerRadius="7,0,0,0" Visibility="Collapsed">
            <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" Margin="28,0">
              <Viewbox Width="44" Height="44"><Canvas Width="20" Height="20"><Path Data="@cloud-off@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
              <TextBlock Text="The catalog could not be loaded" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"
                         HorizontalAlignment="Center" Margin="0,16,0,6"/>
              <TextBlock x:Name="NoCatalogText" x:Uid="fixed" MaxWidth="460" TextWrapping="Wrap" TextAlignment="Center"
                         Foreground="{DynamicResource Muted}"/>
              <WrapPanel HorizontalAlignment="Center" Margin="0,20,0,0">
                <Button x:Name="BtnCatalogRetry" Style="{StaticResource BtnPrimary}" Margin="0,0,8,8" AutomationProperties.Name="Try again">
                  <StackPanel Orientation="Horizontal">
                    <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@arrow-clockwise@" Fill="{DynamicResource OnBtn}"/></Canvas></Viewbox>
                    <TextBlock Text="Try again" VerticalAlignment="Center"/>
                  </StackPanel>
                </Button>
                <Button x:Name="BtnCatalogLog" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0,0,0,8" AutomationProperties.Name="Open the log">
                  <StackPanel Orientation="Horizontal">
                    <Viewbox Width="15" Height="15" Margin="0,0,8,0"><Canvas Width="20" Height="20"><Path Data="@document-text@" Fill="{DynamicResource Fg}"/></Canvas></Viewbox>
                    <TextBlock Text="Open the log" VerticalAlignment="Center"/>
                  </StackPanel>
                </Button>
              </WrapPanel>
            </StackPanel>
          </Border>

          <Border x:Name="LogPanel" Grid.Row="2" Height="200" Visibility="Collapsed"
                  BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
            <DockPanel>
              <DockPanel DockPanel.Dock="Top" Margin="28,6,12,2" LastChildFill="False">
                <TextBlock Text="Detailed log" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource Muted}"
                           VerticalAlignment="Center"/>
                <Button x:Name="BtnClearLog" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Btn}"
                        Height="26" FontSize="12" Padding="10,0" Margin="0"/>
              </DockPanel>
              <RichTextBox x:Name="LogBox" Background="Transparent" Foreground="{DynamicResource Fg}"
                           BorderThickness="0" IsReadOnly="True" FontFamily="Consolas" FontSize="12"
                           VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"
                           Padding="23,2,8,6" AutomationProperties.Name="Detailed log">
                <RichTextBox.ContextMenu>
                  <ContextMenu>
                    <MenuItem Command="ApplicationCommands.Copy" Header="Copy"/>
                    <MenuItem Command="ApplicationCommands.SelectAll" Header="Select all"/>
                  </ContextMenu>
                </RichTextBox.ContextMenu>
              </RichTextBox>
            </DockPanel>
          </Border>

          <!-- ============ question about the plan ============ -->
          <Border x:Name="AskBox" Grid.Row="3" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}"
                  BorderThickness="0,1,0,0" Padding="28,11,28,3" Visibility="Collapsed">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Viewbox Width="18" Height="18" Margin="0,0,10,8">
                <Canvas Width="20" Height="20"><Path Data="@warning@" Fill="{DynamicResource Amber}"/></Canvas>
              </Viewbox>
              <TextBlock x:Name="PlanAskText" x:Uid="fixed" Grid.Column="1" Margin="0,0,16,8" VerticalAlignment="Center" TextWrapping="Wrap"/>
              <WrapPanel Grid.Column="2" MaxWidth="520" VerticalAlignment="Center">
                <Button x:Name="BtnAskKeep" Content="Keep" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0,0,8,8"/>
                <Button x:Name="BtnAskDrop" x:Uid="fixed" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0,0,0,8"/>
              </WrapPanel>
            </Grid>
          </Border>

          <!-- ============ question before the window closes during a run ============ -->
          <Border x:Name="CloseBox" Grid.Row="3" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}"
                  BorderThickness="0,1,0,0" Padding="28,11,28,3" Visibility="Collapsed">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Viewbox Width="18" Height="18" Margin="0,0,10,8">
                <Canvas Width="20" Height="20"><Path Data="@warning@" Fill="{DynamicResource Amber}"/></Canvas>
              </Viewbox>
              <TextBlock x:Name="CloseText" x:Uid="fixed" Grid.Column="1" Margin="0,0,16,8" VerticalAlignment="Center" TextWrapping="Wrap"/>
              <WrapPanel Grid.Column="2" MaxWidth="520" VerticalAlignment="Center">
                <Button x:Name="BtnKeepRunning" x:Uid="fixed" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0,0,8,8"/>
                <Button x:Name="BtnStopClose" Content="Stop after this task and close" Style="{StaticResource Btn}" FontWeight="SemiBold" Margin="0,0,0,8"/>
              </WrapPanel>
            </Grid>
          </Border>

          <!-- ============ bottom bar: the plan, or the status of a run ============ -->
          <Border x:Name="BarBox" Grid.Row="4" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}"
                  BorderThickness="0,1,0,0" Padding="28,7,12,7">
            <DockPanel>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <TextBlock x:Name="RestartPending" Text="Restart pending" Visibility="Collapsed"
                           Foreground="{DynamicResource Amber}" FontSize="12" VerticalAlignment="Center" Margin="0,0,14,0"
                           Background="Transparent"
                           ToolTip="Windows is waiting for a restart to finish an installation or update."/>
                <Button x:Name="BtnShowRun" x:Uid="fixed" Style="{StaticResource Btn}" Visibility="Collapsed"/>
                <Button x:Name="BtnDetails" Content="Detailed log" Style="{StaticResource Btn}" Margin="0"/>
                <StackPanel x:Name="PlanButtons" Orientation="Horizontal" Margin="8,0,16,0" Visibility="Collapsed">
                  <Button x:Name="BtnPlanClear" Content="Clear plan" Style="{StaticResource Btn}"/>
                  <Button x:Name="BtnPlanReview" Content="Review plan" Style="{StaticResource BtnPrimary}" Margin="0"/>
                  <Button x:Name="BtnPlanRun" x:Uid="fixed" Style="{StaticResource BtnPrimary}" Margin="0"/>
                </StackPanel>
              </StackPanel>
              <Grid Margin="0,0,16,0" VerticalAlignment="Center">
                <StackPanel x:Name="StatusBox">
                  <TextBlock x:Name="StatusText" FontSize="12" Foreground="{DynamicResource Muted}"
                             TextTrimming="CharacterEllipsis"/>
                  <ProgressBar x:Name="Bar" Height="4" Margin="0,6,0,0" Minimum="0" Maximum="100" Value="0"/>
                </StackPanel>
                <StackPanel x:Name="PlanBox" Margin="0,4" Visibility="Collapsed">
                  <TextBlock x:Name="PlanBarTitle" x:Uid="fixed" FontWeight="SemiBold" TextWrapping="Wrap"/>
                  <TextBlock x:Name="PlanBarText" x:Uid="fixed" FontSize="13" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
                </StackPanel>
              </Grid>
            </DockPanel>
          </Border>
        </Grid>
      </Border>
    </Grid>

    <!-- ============ search everywhere, 89-Search.ps1 ============ -->
    <!-- The shade lets the mouse through over the title bar, so its buttons go on working. -->
    <Grid x:Name="FindLayer" Grid.RowSpan="2" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle"
          KeyboardNavigation.ControlTabNavigation="None">
      <Grid.RowDefinitions><RowDefinition Height="48"/><RowDefinition Height="*"/></Grid.RowDefinitions>
      <Rectangle Grid.RowSpan="2" Fill="#80000000" IsHitTestVisible="False"/>
      <Border x:Name="FindShade" Grid.Row="1" Background="Transparent">
        <Border x:Name="FindCard" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="8"
                MaxWidth="640" Margin="20,22,20,40" VerticalAlignment="Top">
          <DockPanel>
            <DockPanel DockPanel.Dock="Top" Height="52" Margin="18,0,8,0">
              <Viewbox DockPanel.Dock="Left" Width="18" Height="18" Margin="0,0,12,0"><Canvas Width="20" Height="20"><Path Data="@search@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
              <Button x:Name="BtnFindClose" DockPanel.Dock="Right" Style="{StaticResource IconButton}" Width="36" Height="36" VerticalAlignment="Center"
                      AutomationProperties.Name="Close" ToolTip="Close">
                <Viewbox Width="18" Height="18"><Canvas Width="20" Height="20"><Path Data="@dismiss@" Fill="{DynamicResource Muted}"/></Canvas></Viewbox>
              </Button>
              <Grid>
                <TextBox x:Name="FindBox" Style="{StaticResource FindInput}" MaxLength="100" AutomationProperties.Name="Search everywhere"/>
                <TextBlock x:Name="FindHint" Text="App, tweak, preset or action" FontSize="16" Foreground="{DynamicResource Muted}" Margin="2,0,0,0"
                           VerticalAlignment="Center" IsHitTestVisible="False" TextTrimming="CharacterEllipsis"/>
              </Grid>
            </DockPanel>
            <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="18,9">
              <DockPanel>
                <TextBlock x:Name="FindCount" x:Uid="fixed" DockPanel.Dock="Right" FontSize="12" Foreground="{DynamicResource Muted}" Margin="16,0,0,0"/>
                <TextBlock Text="Arrows: select, Enter: open, Esc: close" FontSize="12" Foreground="{DynamicResource Muted}"/>
              </DockPanel>
            </Border>
            <Border BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
              <Grid>
                <ListBox x:Name="FindList" Style="{StaticResource FindResults}" AutomationProperties.Name="Search results"/>
                <TextBlock x:Name="FindNone" Text="Nothing found. Try a shorter word." Foreground="{DynamicResource Muted}" Margin="18,24" TextWrapping="Wrap"
                           Visibility="Collapsed"/>
              </Grid>
            </Border>
          </DockPanel>
        </Border>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# Fluent icons are drawn for the nonzero fill rule (F1), WPF assumes the other.
$Xaml = [regex]::Replace($XamlHead + $XamlStyles + $XamlFrame + $XamlPages + $XamlFoot, '@(logo:)?([\w-]+)@', {
    param($m)
    'F1 ' + $(if ($m.Groups[1].Success) { $LogoData[$m.Groups[2].Value] } else { $IconData[$m.Groups[2].Value] })
})
