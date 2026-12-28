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
            <RadioButton x:Name="NavApps" Style="{StaticResource Nav}" AutomationProperties.Name="Apps">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@apps@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavAppsText" Text="Apps" VerticalAlignment="Center"/>
              </StackPanel>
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
            <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}" AutomationProperties.Name="History">
              <StackPanel Orientation="Horizontal">
                <Viewbox Width="18" Height="18" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path Data="@history@" Style="{StaticResource NavIcon}"/></Canvas></Viewbox>
                <TextBlock x:Name="NavHistoryText" Text="History" VerticalAlignment="Center"/>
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
          </Grid.RowDefinitions>

          <DockPanel Grid.Row="0" Margin="28,22,28,16">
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
            <StackPanel>
              <TextBlock x:Name="PageTitle" FontSize="26" FontWeight="SemiBold"/>
              <TextBlock x:Name="PageSub" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
'@

$XamlPages = @'
          <TabControl x:Name="Tabs" Grid.Row="1" Style="{StaticResource Pages}">
            <TabItem x:Uid="fixed" Header="apps" Focusable="False" AutomationProperties.Name="Apps">
              <DockPanel>
                <WrapPanel DockPanel.Dock="Top" Margin="28,0,20,4">
                  <TextBlock Text="Preset" VerticalAlignment="Center" Foreground="{DynamicResource Muted}" Margin="0,0,8,6"/>
                  <ComboBox x:Name="PresetCombo" Width="230" Margin="0,0,8,6" AutomationProperties.Name="Preset"/>
                  <Button x:Name="BtnApplyPreset" Content="Select" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                  <Button x:Name="BtnImport" Content="Import" Style="{StaticResource Btn}" Margin="0,0,8,6"
                          ToolTip="Tick what a saved list names. Nothing is installed."/>
                  <Button x:Name="BtnExport" Content="Export" Style="{StaticResource Btn}" Margin="0,0,8,6"
                          ToolTip="Save what is ticked as a list."/>
                  <CheckBox x:Name="HideInstalled" Content="Hide installed" VerticalAlignment="Center"
                            Margin="6,0,0,6" FontSize="13"/>
                </WrapPanel>
                <Border DockPanel.Dock="Bottom" Padding="28,10,20,4" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
                  <WrapPanel>
                    <Button x:Name="BtnInstall"   Content="Install selected"   Style="{StaticResource BtnPrimary}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnUninstall" Content="Uninstall selected" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnUpdate"    Content="Update selected"    Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnSelectUpdates" Content="Select updates" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnAppsNone"  Content="Clear selection" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <CheckBox x:Name="Reinstall" Content="Reinstall" VerticalAlignment="Center" Margin="4,0,8,6" FontSize="13"
                              ToolTip="Also run the installer for apps that are already installed."/>
                    <TextBlock x:Name="AppsCount" VerticalAlignment="Center" Margin="6,0,0,6" Foreground="{DynamicResource Muted}"/>
                  </WrapPanel>
                </Border>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                  <StackPanel x:Name="AppsPanel" Margin="28,6,16,0"/>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="tweaks" Focusable="False" AutomationProperties.Name="System tweaks">
              <DockPanel>
                <Border DockPanel.Dock="Bottom" Padding="28,10,20,4" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
                  <WrapPanel>
                    <Button x:Name="BtnTweakApply" Content="Apply selected" Style="{StaticResource BtnPrimary}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnTweakUndo"  Content="Undo selected"  Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnTweaksNone" Content="Clear selection" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <TextBlock x:Name="TweaksCount" VerticalAlignment="Center" Margin="6,0,0,6" Foreground="{DynamicResource Muted}"/>
                  </WrapPanel>
                </Border>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                  <StackPanel x:Name="TweaksPanel" Margin="28,0,16,0"/>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="scripts" Focusable="False" AutomationProperties.Name="Scripts">
              <DockPanel>
                <Border DockPanel.Dock="Bottom" Padding="28,10,20,4" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
                  <WrapPanel>
                    <Button x:Name="BtnRunScripts"  Content="Run selected" Style="{StaticResource BtnPrimary}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnScriptsNone" Content="Clear selection" Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                    <TextBlock x:Name="ScriptsCount" VerticalAlignment="Center" Margin="6,0,0,6" Foreground="{DynamicResource Muted}"/>
                  </WrapPanel>
                </Border>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                  <StackPanel x:Name="ScriptsPanel" Margin="28,0,16,0"/>
                </ScrollViewer>
              </DockPanel>
            </TabItem>

            <TabItem x:Uid="fixed" Header="history" Focusable="False" AutomationProperties.Name="History">
              <DockPanel>
                <Border DockPanel.Dock="Bottom" Padding="28,10,20,4" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
                  <WrapPanel>
                    <Button x:Name="BtnRestore"        Content="Restore selected" Style="{StaticResource BtnPrimary}" Margin="0,0,8,6"/>
                    <Button x:Name="BtnRetry"          Content="Retry failed"     Style="{StaticResource Btn}" Margin="0,0,8,6" IsEnabled="False"/>
                    <Button x:Name="BtnHistoryRefresh" Content="Refresh"          Style="{StaticResource Btn}" Margin="0,0,8,6"/>
                  </WrapPanel>
                </Border>
                <Grid Margin="28,0,16,0">
                  <ListBox x:Name="HistoryList" Padding="0" HorizontalContentAlignment="Stretch" SelectionMode="Single"
                           ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.CanContentScroll="False"/>
                  <TextBlock x:Name="HistoryEmpty" Text="No operations recorded yet." Visibility="Collapsed"
                             Foreground="{DynamicResource Muted}" IsHitTestVisible="False"/>
                </Grid>
              </DockPanel>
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
                              <ComboBoxItem Tag="apps" Content="Apps"/>
                              <ComboBoxItem Tag="tweaks" Content="System tweaks"/>
                              <ComboBoxItem Tag="scripts" Content="Scripts"/>
                              <ComboBoxItem Tag="history" Content="History"/>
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
          </TabControl>
'@

$XamlFoot = @'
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

          <Border Grid.Row="3" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}"
                  BorderThickness="0,1,0,0" Padding="28,7,12,7">
            <DockPanel>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <TextBlock x:Name="RestartPending" Text="Restart pending" Visibility="Collapsed"
                           Foreground="{DynamicResource Amber}" FontSize="12" VerticalAlignment="Center" Margin="0,0,14,0"
                           Background="Transparent"
                           ToolTip="Windows is waiting for a restart to finish an installation or update."/>
                <Button x:Name="BtnCancel" Content="Cancel" Style="{StaticResource Btn}" IsEnabled="False"/>
                <Button x:Name="BtnDetails" Content="Detailed log" Style="{StaticResource Btn}" Margin="0"/>
              </StackPanel>
              <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                <TextBlock x:Name="StatusText" FontSize="12" Foreground="{DynamicResource Muted}"
                           TextTrimming="CharacterEllipsis"/>
                <ProgressBar x:Name="Bar" Height="4" Margin="0,6,0,0" Minimum="0" Maximum="100" Value="0"/>
              </StackPanel>
            </DockPanel>
          </Border>
        </Grid>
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
